//! Video Cortex Project Bootstrapper & Starter Workspace Scaffolder.
//!
//! Creates a complete, self-contained Video Cortex documentary / motion-graphics
//! project directory (`cast_script.json`, `film.jsx`, `film.json`, `assets/`,
//! `moodboard/`, `storyboard/`, and `README.md`) configured for 4x MSAA PBR,
//! `procedural://hdri_workshop` IBL, depth Contact SSAO, Vizvim `kodak_500t`
//! photochemical emulation, GPU transitions, and a procedural documentary score.

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};

/// Configuration for bootstrapping a new Video Cortex starter project workspace.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScaffoldConfig {
    pub out_dir: PathBuf,
    pub title: String,
    pub aspect: String,
    pub fps: u32,
}

impl Default for ScaffoldConfig {
    fn default() -> Self {
        Self {
            out_dir: PathBuf::from("./video-cortex-project"),
            title: "Untitled Documentary".to_string(),
            aspect: "9:16".to_string(),
            fps: 30,
        }
    }
}

/// Summary of directories and starter files written by [`scaffold_project`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ScaffoldReport {
    pub project_dir: PathBuf,
    pub created_files: Vec<PathBuf>,
}

fn resolve_aspect(raw: &str) -> Result<(u32, u32, &'static str)> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "9:16" | "vertical" | "portrait" | "shorts" | "reels" => Ok((1080, 1920, "9:16")),
        "16:9" | "landscape" | "horizontal" | "widescreen" | "youtube" => Ok((1920, 1080, "16:9")),
        "1:1" | "square" => Ok((1080, 1080, "1:1")),
        other => bail!(
            "Unsupported aspect ratio `{other}` (expected `9:16`, `16:9`, or `1:1`)"
        ),
    }
}

fn resolve_dsl_import_specifier() -> String {
    if let Ok(explicit) = std::env::var("VELLO_MOTION_DSL") {
        let trimmed = explicit.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    if let Some(manifest_dir) = option_env!("CARGO_MANIFEST_DIR") {
        let manifest_dsl = Path::new(manifest_dir).join("bridge/dsl.mjs");
        if manifest_dsl.is_file() {
            return format!("file://{}", manifest_dsl.display());
        }
    }
    "../bridge/dsl.mjs".to_string()
}

fn build_cast_script(title: &str, width: u32, height: u32, fps: u32) -> Value {
    json!({
        "title": title,
        "fps": fps,
        "width": width,
        "height": height,
        "cast": {
            "narrator": {
                "profile": "narrator_warm",
                "gain": 0.96,
                "pan": 0.0,
                "ref_audio": "",
                "ref_text": ""
            }
        },
        "lines": [
            {
                "id": "s01_opening_hook",
                "scene_id": "s01_opening_hook",
                "title": format!("{title} — Opening Hook"),
                "speaker": "narrator",
                "text": format!("[calm, authoritative] Every enduring story begins with one overlooked detail inside {title}."),
                "pause_after_sec": 0.35
            },
            {
                "id": "s02_mechanical_detail",
                "scene_id": "s02_mechanical_detail",
                "title": "Precision & Friction",
                "speaker": "narrator",
                "text": "[focused, intense] Under real load, machined steel and sparks expose what ordinary blueprints hide.",
                "pause_after_sec": 0.35
            },
            {
                "id": "s03_finale_card",
                "scene_id": "s03_finale_card",
                "title": format!("{title} — Finale"),
                "speaker": "narrator",
                "text": "[warm, resonant] Built end to end in Video Cortex, ready for your archival plates and voice cast.",
                "pause_after_sec": 0.45
            }
        ]
    })
}

fn build_starter_film_ir(title: &str, width: u32, height: u32, fps: u32) -> Value {
    let is_portrait = height > width;
    let scene_dur = (fps * 3).max(30);
    let last_f = scene_dur - 1;
    let mid_f = scene_dur / 2;
    let overlap = (fps / 2).clamp(6, scene_dur / 3);
    let total_frames = scene_dur * 3 - overlap * 2;
    let duration_sec = ((total_frames as f64 / fps as f64) * 100.0).round() / 100.0;
    let p_frames = [scene_dur / 8, mid_f, (scene_dur * 7) / 8];

    let title_upper = title.to_uppercase();
    let pad: [u32; 4] = if is_portrait {
        [170, 72, 220, 72]
    } else {
        [88, 120, 108, 120]
    };
    let h1_size = if is_portrait { 56 } else { 64 };
    let finale_size = if is_portrait { 66 } else { 78 };
    let kicker_size = if is_portrait { 24 } else { 22 };
    let badge_size = if is_portrait { 38 } else { 42 };
    let callout_size = if is_portrait { 26 } else { 30 };
    let cam_z_1: f64 = if is_portrait { 4.8 } else { 4.2 };
    let cam_z_2: f64 = if is_portrait { 5.8 } else { 4.9 };

    let s2_t = ((scene_dur - overlap) as f64 / fps as f64 * 100.0).round() / 100.0;
    let s3_t = ((scene_dur * 2 - overlap * 2) as f64 / fps as f64 * 100.0).round() / 100.0;

    let scene1 = build_scene_opening_hook(
        title,
        &title_upper,
        width,
        height,
        fps,
        scene_dur,
        last_f,
        p_frames,
        pad,
        h1_size,
        kicker_size,
        badge_size,
        cam_z_1,
    );
    let scene2 = build_scene_mechanical_detail(
        width,
        height,
        fps,
        scene_dur,
        last_f,
        overlap,
        p_frames,
        pad,
        kicker_size,
        callout_size,
        cam_z_2,
    );
    let scene3 = build_scene_finale_card(
        title,
        &title_upper,
        width,
        height,
        fps,
        scene_dur,
        last_f,
        overlap,
        p_frames,
        pad,
        finale_size,
    );

    json!({
        "version": 1,
        "width": width,
        "height": height,
        "fps": fps,
        "grade": {
            "look": "kodak_500t",
            "halation": 0.72,
            "grain": 0.48
        },
        "audio_map": {
            "sample_rate": 48000,
            "duration_sec": duration_sec,
            "sfx_gain": 0.76,
            "reverb_mix": 0.18,
            "auto_transition_sfx": true,
            "procedural_score": {
                "mood": "tense_documentary",
                "bpm": 110.0,
                "root_hz": 73.42,
                "gain": 0.30,
                "duck_weight": 0.80,
                "accent_times_sec": [0.0, s2_t, s3_t]
            },
            "sfx": [
                {
                    "time_sec": 0.12,
                    "kind": { "type": "sub_drop", "start_hz": 84.0, "end_hz": 28.0, "dur_s": 0.72 },
                    "pan": 0.0,
                    "gain": 0.88
                },
                {
                    "time_sec": s2_t,
                    "kind": { "type": "metallic_impact", "material": "steel", "size": 1.05, "hardness": 0.82, "decay_s": 0.60 },
                    "pan": 0.1,
                    "gain": 0.80
                },
                {
                    "time_sec": (s2_t + 0.35),
                    "kind": { "type": "spark_crackle", "dur_s": 1.4, "density": 40.0 },
                    "pan": 0.0,
                    "gain": 0.65
                },
                {
                    "time_sec": s3_t,
                    "kind": { "type": "sub_drop", "start_hz": 88.0, "end_hz": 27.0, "dur_s": 0.80 },
                    "pan": 0.0,
                    "gain": 0.90
                }
            ]
        },
        "scenes": [scene1, scene2, scene3]
    })
}

#[allow(clippy::too_many_arguments)]
fn build_scene_opening_hook(
    title: &str,
    title_upper: &str,
    width: u32,
    height: u32,
    fps: u32,
    scene_dur: u32,
    last_f: u32,
    p_frames: [u32; 3],
    pad: [u32; 4],
    h1_size: u32,
    kicker_size: u32,
    badge_size: u32,
    cam_z_1: f64,
) -> Value {
    let objects = json!([
        {
            "id": "studio_window",
            "type": "plane3d",
            "width": 5.8,
            "height": 5.8,
            "transform": { "position": [-0.5, 0.8, -2.5], "rotation_deg": [0.0, 6.0, 0.0] },
            "material": {
                "texture": "procedural://window_grid",
                "color": "#FFE5BA",
                "emissive": "#FFAA55",
                "emissive_strength": 0.42,
                "unlit": true
            }
        },
        {
            "id": "wood_desk",
            "type": "box3d",
            "width": 5.6,
            "height": 0.18,
            "depth": 4.0,
            "transform": { "position": [0.0, -1.25, 0.2], "rotation_deg": [11.0, 0.0, 0.0] },
            "material": {
                "texture": "procedural://wood_desk",
                "color": "#D4AC82",
                "metallic": 0.06,
                "roughness": 0.68
            }
        },
        {
            "id": "blueprint_plate",
            "type": "plane3d",
            "width": 2.6,
            "height": 1.9,
            "transform": { "position": [0.0, -1.08, 0.28], "rotation_deg": [-79.0, 0.0, -5.0] },
            "material": {
                "texture": "procedural://blueprint_grid",
                "color": "#F3E8D0",
                "roughness": 0.82
            }
        }
    ]);

    let nodes = json!([
        {
            "type": "flex_box",
            "style": {
                "width": width,
                "height": height,
                "padding": pad,
                "justify_content": "space_between",
                "align_items": "center"
            },
            "children": [
                {
                    "type": "flex_box",
                    "style": { "align_items": "center", "gap": 14 },
                    "children": [
                        {
                            "type": "text",
                            "text": "VIDEO CORTEX · STARTER PROJECT",
                            "font_family": "mono",
                            "font_weight": "bold",
                            "font_size": kicker_size,
                            "letter_spacing": 4.0,
                            "color": "#F5C06B",
                            "opacity": { "input": [4, 18], "output": [0.0, 0.95], "easing": "linear", "clamp": true }
                        },
                        {
                            "type": "text",
                            "text": title_upper,
                            "font_family": "sans",
                            "font_weight": "extrabold",
                            "font_size": h1_size,
                            "color": "#FFF8EE",
                            "align": "center",
                            "transform": {
                                "translate_y": {
                                    "spring": { "from": 24.0, "to": 0.0, "start_frame": 6.0, "stiffness": 165.0, "damping": 20.0, "mass": 1.0, "initial_velocity": 0.0 }
                                }
                            },
                            "opacity": { "input": [6, 22], "output": [0.0, 1.0], "easing": "linear", "clamp": true }
                        }
                    ]
                },
                {
                    "type": "highlighter_span",
                    "text": "4X MSAA PBR · KODAK 500T",
                    "font_family": "sans",
                    "font_weight": "extrabold",
                    "font_size": badge_size,
                    "text_color": "#16110D",
                    "highlight_color": "#F5B841",
                    "progress": { "input": [24, 48], "output": [0.0, 1.0], "easing": "ease_out_cubic", "clamp": true }
                }
            ]
        }
    ]);

    json!({
        "id": "s01_opening_hook",
        "overlap_prev_frames": 0,
        "transition": "cut",
        "scene": {
            "version": 1,
            "canvas": {
                "width": width,
                "height": height,
                "fps": fps,
                "duration_frames": scene_dur,
                "bg_color": "#110E0B"
            },
            "fonts": {},
            "meta": {
                "title": format!("{title} — Opening Hook"),
                "beat": "Hook",
                "speaker": "Narrator",
                "narration": format!("Every enduring story begins with one overlooked detail inside {title}."),
                "camera_notes": "Slow tungsten push-in over archival desk with workshop IBL and depth Contact SSAO.",
                "status": "draft",
                "preview_frames": p_frames,
                "sources": [
                    {
                        "title": "Procedural Workshop Studio Plate",
                        "asset": "procedural://window_grid",
                        "license": "Procedural Video Cortex Plate",
                        "creator": "Video Cortex"
                    }
                ]
            },
            "cinema": {
                "ambient_color": "#FFE4C2",
                "ambient_strength": 0.26,
                "fog_color": "#110D0A",
                "fog_density": 0.04,
                "env_hdri": "procedural://hdri_workshop",
                "env_intensity": 1.15,
                "camera": {
                    "position": [
                        { "input": [0, last_f], "output": [-0.18, 0.16], "easing": "ease_in_out_cubic", "clamp": true },
                        { "input": [0, last_f], "output": [0.42, -0.18], "easing": "ease_in_out_cubic", "clamp": true },
                        { "input": [0, last_f], "output": [cam_z_1, cam_z_1 - 0.85], "easing": "ease_out_cubic", "clamp": true }
                    ],
                    "target": [0.0, -0.22, 0.0],
                    "fov_deg": 38.0,
                    "focus_distance": { "input": [0, last_f], "output": [cam_z_1 - 0.2, cam_z_1 - 1.3], "easing": "ease_in_out_cubic", "clamp": true },
                    "aperture": 0.52,
                    "shake_amp": 0.01,
                    "shake_freq": 1.8
                },
                "lights": [
                    { "position": [-2.6, 3.4, 4.2], "color": "#FFD69C", "intensity": 4.2 },
                    { "position": [3.0, 1.8, 2.4], "color": "#E86140", "intensity": 2.2 },
                    { "position": [0.0, -1.6, 2.8], "color": "#FFE9C8", "intensity": 1.3 }
                ],
                "post_fx": {
                    "dof_enabled": true,
                    "dof_max_blur": 13.0,
                    "motion_blur_shutter": 0.35,
                    "bloom_threshold": 0.86,
                    "bloom_intensity": 0.36,
                    "vignette": 0.40,
                    "film_grain": 0.036,
                    "exposure": 1.06,
                    "contrast": 1.07,
                    "saturation": 0.98,
                    "warmth": 0.18,
                    "chromatic_aberration": 0.10,
                    "ssao_strength": 0.45,
                    "ssao_radius": 0.28
                },
                "objects": objects
            },
            "backdrops": [],
            "nodes": nodes
        }
    })
}

#[allow(clippy::too_many_arguments)]
fn build_scene_mechanical_detail(
    width: u32,
    height: u32,
    fps: u32,
    scene_dur: u32,
    last_f: u32,
    overlap: u32,
    p_frames: [u32; 3],
    pad: [u32; 4],
    kicker_size: u32,
    callout_size: u32,
    cam_z_2: f64,
) -> Value {
    let objects = json!([
        {
            "id": "hero_machined_disc",
            "type": "disc3d",
            "outer_radius": 1.32,
            "inner_radius": 0.34,
            "thickness": 0.15,
            "slots": 6,
            "segments": 48,
            "transform": {
                "position": [0.0, 0.0, 0.0],
                "rotation_deg": [78.0, 0.0, { "input": [0, last_f], "output": [0.0, 320.0], "easing": "linear", "clamp": true }]
            },
            "material": {
                "texture": "procedural://radial_metal",
                "color": "#DCE4EC",
                "metallic": 0.94,
                "roughness": 0.22,
                "rim_color": "#FF9852",
                "rim_strength": 0.75
            }
        },
        {
            "id": "drive_gear",
            "type": "gear3d",
            "outer_radius": 0.72,
            "inner_radius": 0.24,
            "thickness": 0.14,
            "teeth": 16,
            "transform": {
                "position": [0.0, -0.58, 0.0],
                "rotation_deg": [78.0, 0.0, { "input": [0, last_f], "output": [0.0, -240.0], "easing": "linear", "clamp": true }]
            },
            "material": {
                "texture": "procedural://radial_metal",
                "color": "#F0BE59",
                "metallic": 0.88,
                "roughness": 0.26
            }
        },
        {
            "id": "ballistic_sparks",
            "type": "spark_emitter3d",
            "count": 44,
            "radius": 1.25,
            "speed": 1.75,
            "streak_length": 0.28,
            "seed": 2026,
            "transform": { "position": [0.0, 0.0, 0.0], "rotation_deg": [78.0, 0.0, 0.0] },
            "material": {
                "texture": "procedural://spark_streak",
                "emissive": "#FF7B24",
                "emissive_strength": 3.8
            }
        }
    ]);

    let nodes = json!([
        {
            "type": "flex_box",
            "style": {
                "width": width,
                "height": height,
                "padding": pad,
                "justify_content": "space_between",
                "align_items": "center"
            },
            "children": [
                {
                    "type": "text",
                    "text": "MACHINED 3D CUTAWAY · HDRI IBL + SSAO",
                    "font_family": "mono",
                    "font_weight": "bold",
                    "font_size": kicker_size,
                    "letter_spacing": 3.0,
                    "color": "#FF9248",
                    "opacity": { "input": [6, 20], "output": [0.0, 0.94], "easing": "linear", "clamp": true }
                },
                {
                    "type": "rect",
                    "fill": "#0A0A0CD4",
                    "stroke": "#FF6A2B",
                    "stroke_width": 2.0,
                    "border_radius": 8.0,
                    "style": { "padding": [14, 28] },
                    "opacity": { "input": [16, 30], "output": [0.0, 1.0], "easing": "linear", "clamp": true },
                    "children": [
                        {
                            "type": "text",
                            "text": "[  REPLACE WITH YOUR HERO PROP OR .GLB  ]",
                            "font_family": "mono",
                            "font_weight": "bold",
                            "font_size": callout_size,
                            "letter_spacing": 2.0,
                            "color": "#FFF6EC"
                        }
                    ]
                }
            ]
        }
    ]);

    json!({
        "id": "s02_mechanical_detail",
        "overlap_prev_frames": overlap,
        "transition": "whip_pan_left",
        "audio_transition": {
            "filter_sweep": "low_pass_open",
            "sweep_dur_sec": 0.65
        },
        "scene": {
            "version": 1,
            "canvas": {
                "width": width,
                "height": height,
                "fps": fps,
                "duration_frames": scene_dur,
                "bg_color": "#09080A"
            },
            "fonts": {},
            "meta": {
                "title": "Precision & Friction",
                "beat": "Detail",
                "speaker": "Narrator",
                "narration": "Under real load, machined steel and sparks expose what ordinary blueprints hide.",
                "camera_notes": "Orbit machined lathe-turned PBR clutch disc with radial_metal maps, IBL reflections & ballistic sparks.",
                "status": "draft",
                "preview_frames": p_frames,
                "sources": []
            },
            "cinema": {
                "ambient_color": "#2E262A",
                "ambient_strength": 0.24,
                "fog_color": "#09080A",
                "fog_density": 0.05,
                "env_hdri": "procedural://hdri_workshop",
                "env_intensity": 1.25,
                "camera": {
                    "position": [
                        { "input": [0, last_f], "output": [-1.2, 1.1], "easing": "ease_in_out_cubic", "clamp": true },
                        { "input": [0, last_f], "output": [1.35, 0.85], "easing": "ease_in_out_cubic", "clamp": true },
                        { "input": [0, last_f], "output": [cam_z_2, cam_z_2 - 0.9], "easing": "ease_out_cubic", "clamp": true }
                    ],
                    "target": [0.0, 0.0, 0.0],
                    "fov_deg": 40.0,
                    "focus_distance": cam_z_2 - 0.5,
                    "aperture": 0.30,
                    "shake_amp": 0.012,
                    "shake_freq": 3.0
                },
                "lights": [
                    { "position": [3.2, 4.0, 4.0], "color": "#FFFFFF", "intensity": 4.6 },
                    { "position": [-3.4, -1.4, 2.6], "color": "#FF6024", "intensity": 4.8 },
                    { "position": [0.0, 2.4, -3.2], "color": "#88B4FF", "intensity": 2.4 }
                ],
                "post_fx": {
                    "dof_enabled": true,
                    "dof_max_blur": 12.0,
                    "motion_blur_shutter": 0.42,
                    "bloom_threshold": 0.82,
                    "bloom_intensity": 0.62,
                    "vignette": 0.45,
                    "film_grain": 0.032,
                    "exposure": 1.06,
                    "contrast": 1.09,
                    "saturation": 1.04,
                    "warmth": 0.08,
                    "chromatic_aberration": 0.14,
                    "ssao_strength": 0.45,
                    "ssao_radius": 0.28
                },
                "objects": objects
            },
            "backdrops": [],
            "nodes": nodes
        }
    })
}

#[allow(clippy::too_many_arguments)]
fn build_scene_finale_card(
    title: &str,
    title_upper: &str,
    width: u32,
    height: u32,
    fps: u32,
    scene_dur: u32,
    last_f: u32,
    overlap: u32,
    p_frames: [u32; 3],
    pad: [u32; 4],
    finale_size: u32,
) -> Value {
    let objects = json!([
        {
            "id": "topo_backdrop",
            "type": "plane3d",
            "width": 5.4,
            "height": 5.4,
            "transform": { "position": [0.0, 0.0, -2.6], "rotation_deg": [-6.0, 0.0, 3.0] },
            "material": {
                "texture": "procedural://topo_map",
                "color": "#F5E9D3",
                "roughness": 0.78
            }
        },
        {
            "id": "emblem_gear",
            "type": "gear3d",
            "outer_radius": 0.95,
            "inner_radius": 0.34,
            "thickness": 0.18,
            "teeth": 18,
            "transform": {
                "position": [0.0, -0.05, -1.75],
                "rotation_deg": [12.0, 0.0, { "input": [0, last_f], "output": [0.0, -180.0], "easing": "linear", "clamp": true }]
            },
            "material": {
                "texture": "procedural://radial_metal",
                "color": "#F5C458",
                "metallic": 0.86,
                "roughness": 0.25,
                "rim_color": "#FFF4CC",
                "rim_strength": 1.0
            }
        }
    ]);

    let nodes = json!([
        {
            "type": "flex_box",
            "style": {
                "width": width,
                "height": height,
                "padding": pad,
                "justify_content": "end",
                "align_items": "center"
            },
            "children": [
                {
                    "type": "rect",
                    "fill": "#0D0C0EE0",
                    "stroke": "#F5B84166",
                    "stroke_width": 1.5,
                    "border_radius": 12.0,
                    "style": { "padding": [22, 34], "align_items": "center", "gap": 12 },
                    "opacity": { "input": [12, 28], "output": [0.0, 1.0], "easing": "linear", "clamp": true },
                    "children": [
                        {
                            "type": "text",
                            "text": title_upper,
                            "font_family": "sans",
                            "font_weight": "extrabold",
                            "font_size": finale_size,
                            "letter_spacing": 3.0,
                            "color": "#FFFFFF",
                            "align": "center",
                            "transform": {
                                "translate_y": {
                                    "spring": { "from": 22.0, "to": 0.0, "start_frame": 12.0, "stiffness": 170.0, "damping": 18.0, "mass": 1.0, "initial_velocity": 0.0 }
                                }
                            }
                        },
                        {
                            "type": "text",
                            "text": "VIDEO CORTEX · RUST VULKAN PBR + VIZVIM 500T",
                            "font_family": "mono",
                            "font_weight": "semibold",
                            "font_size": 19.0,
                            "letter_spacing": 2.0,
                            "color": "#F5C06B"
                        }
                    ]
                }
            ]
        }
    ]);

    json!({
        "id": "s03_finale_card",
        "overlap_prev_frames": overlap,
        "transition": "anamorphic_streak_wipe",
        "audio_transition": {
            "filter_sweep": "high_pass_open",
            "sweep_dur_sec": 0.55
        },
        "scene": {
            "version": 1,
            "canvas": {
                "width": width,
                "height": height,
                "fps": fps,
                "duration_frames": scene_dur,
                "bg_color": "#090A0E"
            },
            "fonts": {},
            "grade": {
                "look": "kodak_500t",
                "anamorphic_flare": 0.42,
                "halation": 0.78
            },
            "meta": {
                "title": format!("{title} — Finale"),
                "beat": "Resolution",
                "speaker": "Narrator",
                "narration": "Built end to end in Video Cortex, ready for your archival plates and voice cast.",
                "camera_notes": "Smooth push toward archival topo plate and rotating machined emblem.",
                "status": "draft",
                "preview_frames": p_frames,
                "sources": []
            },
            "cinema": {
                "ambient_color": "#242834",
                "ambient_strength": 0.28,
                "fog_color": "#090A0E",
                "fog_density": 0.035,
                "env_hdri": "procedural://hdri_workshop",
                "env_intensity": 1.15,
                "camera": {
                    "position": [
                        0.0,
                        0.0,
                        { "input": [0, last_f], "output": [4.4, 3.2], "easing": "ease_out_cubic", "clamp": true }
                    ],
                    "target": [0.0, 0.0, -2.5],
                    "fov_deg": 42.0,
                    "focus_distance": 3.8,
                    "aperture": 0.35,
                    "shake_amp": 0.008,
                    "shake_freq": 2.0
                },
                "lights": [
                    { "position": [2.4, 2.8, 2.2], "color": "#FFF2DE", "intensity": 4.8 },
                    { "position": [-2.6, -1.2, 1.5], "color": "#FF5A36", "intensity": 3.4 },
                    { "position": [0.0, 1.6, -1.2], "color": "#FFD88A", "intensity": 3.2 }
                ],
                "post_fx": {
                    "dof_enabled": true,
                    "dof_max_blur": 12.0,
                    "motion_blur_shutter": 0.35,
                    "bloom_threshold": 0.80,
                    "bloom_intensity": 0.52,
                    "vignette": 0.44,
                    "film_grain": 0.034,
                    "exposure": 1.06,
                    "contrast": 1.08,
                    "saturation": 1.02,
                    "warmth": 0.10,
                    "chromatic_aberration": 0.12,
                    "ssao_strength": 0.45,
                    "ssao_radius": 0.28
                },
                "objects": objects
            },
            "backdrops": [],
            "nodes": nodes
        }
    })
}

fn build_starter_film_jsx(
    title: &str,
    aspect: &str,
    width: u32,
    height: u32,
    fps: u32,
) -> Result<String> {
    let is_portrait = height > width;
    let scene_dur = (fps * 3).max(30);
    let last_f = scene_dur - 1;
    let mid_f = scene_dur / 2;
    let overlap = (fps / 2).clamp(6, scene_dur / 3);
    let total_frames = scene_dur * 3 - overlap * 2;
    let duration_sec = ((total_frames as f64 / fps as f64) * 100.0).round() / 100.0;
    let p0 = scene_dur / 8;
    let p1 = mid_f;
    let p2 = (scene_dur * 7) / 8;
    let s2_t = ((scene_dur - overlap) as f64 / fps as f64 * 100.0).round() / 100.0;
    let s3_t = ((scene_dur * 2 - overlap * 2) as f64 / fps as f64 * 100.0).round() / 100.0;

    let pad = if is_portrait {
        "[170, 72, 220, 72]"
    } else {
        "[88, 120, 108, 120]"
    };
    let h1_size = if is_portrait { 56 } else { 64 };
    let finale_size = if is_portrait { 66 } else { 78 };
    let kicker_size = if is_portrait { 24 } else { 22 };
    let badge_size = if is_portrait { 38 } else { 42 };
    let callout_size = if is_portrait { 26 } else { 30 };
    let cam_z_1: f64 = if is_portrait { 4.8 } else { 4.2 };
    let cam_z_2: f64 = if is_portrait { 5.8 } else { 4.9 };

    let title_upper_js = serde_json::to_string(&title.to_uppercase())?;
    let hook_title_js = serde_json::to_string(&format!("{title} — Opening Hook"))?;
    let finale_title_js = serde_json::to_string(&format!("{title} — Finale"))?;
    let hook_narr_js = serde_json::to_string(&format!(
        "Every enduring story begins with one overlooked detail inside {title}."
    ))?;
    let dsl_import_js = serde_json::to_string(&resolve_dsl_import_specifier())?;

    Ok(format!(
        r##"/**
 * {title} — Video Cortex Starter Film ({aspect} · {width}x{height} @ {fps}fps)
 *
 * Upgraded 4x MSAA PBR + `procedural://hdri_workshop` IBL + Contact SSAO (0.45)
 * + Vizvim `kodak_500t` photochemical grade + GPU transitions + procedural score.
 *
 * Compile to Film IR JSON:
 *   node /path/to/video-cortex/crates/vello-motion/bridge/tsx_to_ir.mjs \
 *     --in film.jsx --out film.json
 */
import {{
  h,
  Film,
  SceneSlide,
  FlexBox,
  Rect,
  Text,
  HighlighterSpan,
  Easing,
  Transition,
  Look,
  FilterSweep,
  ProceduralTex,
  cinemaGrade,
  audioTransition,
  interpolate,
  spring,
}} from {dsl_import_js};

export default function buildStarterFilm() {{
  const TITLE_UPPER = {title_upper_js};

  return (
    <Film
      width={{{width}}}
      height={{{height}}}
      fps={{{fps}}}
      grade={{cinemaGrade({{ look: Look.kodak500T, halation: 0.72, grain: 0.48 }})}}
      audioMap={{{{
        sample_rate: 48000,
        duration_sec: {duration_sec},
        sfx_gain: 0.76,
        reverb_mix: 0.18,
        auto_transition_sfx: true,
        procedural_score: {{
          mood: "tense_documentary",
          bpm: 110,
          root_hz: 73.42,
          gain: 0.30,
          duck_weight: 0.80,
          accent_times_sec: [0.0, {s2_t}, {s3_t}],
        }},
        sfx: [
          {{ time_sec: 0.12, kind: {{ type: "sub_drop", start_hz: 84, end_hz: 28, dur_s: 0.72 }}, pan: 0.0, gain: 0.88 }},
          {{ time_sec: {s2_t}, kind: {{ type: "metallic_impact", material: "steel", size: 1.05, hardness: 0.82, decay_s: 0.60 }}, pan: 0.1, gain: 0.80 }},
          {{ time_sec: {s2_spark}, kind: {{ type: "spark_crackle", dur_s: 1.4, density: 40 }}, pan: 0.0, gain: 0.65 }},
          {{ time_sec: {s3_t}, kind: {{ type: "sub_drop", start_hz: 88, end_hz: 27, dur_s: 0.80 }}, pan: 0.0, gain: 0.90 }},
        ],
      }}}}
    >
      {{/* SCENE 1 — Opening Archival Desk & Tungsten Window */}}
      <SceneSlide
        id="s01_opening_hook"
        durationFrames={{{scene_dur}}}
        bgColor="#110E0B"
        meta={{{{
          title: {hook_title_js},
          beat: "Hook",
          speaker: "Narrator",
          narration: {hook_narr_js},
          camera_notes: "Slow tungsten push-in over archival desk with workshop IBL and depth Contact SSAO.",
          status: "draft",
          preview_frames: [{p0}, {p1}, {p2}],
          sources: [
            {{
              title: "Procedural Workshop Studio Plate",
              asset: ProceduralTex.windowGrid,
              license: "Procedural Video Cortex Plate",
              creator: "Video Cortex",
            }},
          ],
        }}}}
        cinema={{{{
          ambient_color: "#FFE4C2",
          ambient_strength: 0.26,
          fog_color: "#110D0A",
          fog_density: 0.04,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.15,
          camera: {{
            position: [
              interpolate([0, {last_f}], [-0.18, 0.16], {{ easing: Easing.easeInOutCubic }}),
              interpolate([0, {last_f}], [0.42, -0.18], {{ easing: Easing.easeInOutCubic }}),
              interpolate([0, {last_f}], [{cam_z_1}, {cam_z_1_end}], {{ easing: Easing.easeOutCubic }}),
            ],
            target: [0.0, -0.22, 0.0],
            fov_deg: 38,
            focus_distance: interpolate([0, {last_f}], [{cam_z_1_f0}, {cam_z_1_f1}], {{ easing: Easing.easeInOutCubic }}),
            aperture: 0.52,
            shake_amp: 0.01,
            shake_freq: 1.8,
          }},
          lights: [
            {{ position: [-2.6, 3.4, 4.2], color: "#FFD69C", intensity: 4.2 }},
            {{ position: [3.0, 1.8, 2.4], color: "#E86140", intensity: 2.2 }},
            {{ position: [0.0, -1.6, 2.8], color: "#FFE9C8", intensity: 1.3 }},
          ],
          post_fx: {{
            dof_enabled: true,
            dof_max_blur: 13.0,
            motion_blur_shutter: 0.35,
            bloom_threshold: 0.86,
            bloom_intensity: 0.36,
            vignette: 0.40,
            film_grain: 0.036,
            exposure: 1.06,
            contrast: 1.07,
            saturation: 0.98,
            warmth: 0.18,
            chromatic_aberration: 0.10,
            ssao_strength: 0.45,
            ssao_radius: 0.28,
          }},
          objects: [
            {{
              id: "studio_window",
              type: "plane3d",
              width: 5.8,
              height: 5.8,
              transform: {{ position: [-0.5, 0.8, -2.5], rotation_deg: [0, 6, 0] }},
              material: {{
                texture: ProceduralTex.windowGrid,
                color: "#FFE5BA",
                emissive: "#FFAA55",
                emissive_strength: 0.42,
                unlit: true,
              }},
            }},
            {{
              id: "wood_desk",
              type: "box3d",
              width: 5.6,
              height: 0.18,
              depth: 4.0,
              transform: {{ position: [0.0, -1.25, 0.2], rotation_deg: [11, 0, 0] }},
              material: {{
                texture: ProceduralTex.woodDesk,
                color: "#D4AC82",
                metallic: 0.06,
                roughness: 0.68,
              }},
            }},
            {{
              id: "blueprint_plate",
              type: "plane3d",
              width: 2.6,
              height: 1.9,
              transform: {{ position: [0.0, -1.08, 0.28], rotation_deg: [-79, 0, -5] }},
              material: {{
                texture: ProceduralTex.blueprintGrid,
                color: "#F3E8D0",
                roughness: 0.82,
              }},
            }},
          ],
        }}}}
      >
        <FlexBox
          style={{{{
            width: {width},
            height: {height},
            padding: {pad},
            justifyContent: "space_between",
            alignItems: "center",
          }}}}
        >
          <FlexBox style={{{{ alignItems: "center", gap: 14 }}}}>
            <Text
              text="VIDEO CORTEX · STARTER PROJECT"
              fontFamily="mono"
              fontWeight="bold"
              fontSize={{{kicker_size}}}
              letterSpacing={{4}}
              color="#F5C06B"
              opacity={{interpolate([4, 18], [0, 0.95])}}
            />
            <Text
              text={{TITLE_UPPER}}
              fontFamily="sans"
              fontWeight="extrabold"
              fontSize={{{h1_size}}}
              color="#FFF8EE"
              align="center"
              transform={{{{ translateY: spring({{ from: 24, to: 0, startFrame: 6, stiffness: 165, damping: 20 }}) }}}}
              opacity={{interpolate([6, 22], [0, 1])}}
            />
          </FlexBox>

          <HighlighterSpan
            text="4X MSAA PBR · KODAK 500T"
            fontFamily="sans"
            fontWeight="extrabold"
            fontSize={{{badge_size}}}
            textColor="#16110D"
            highlightColor="#F5B841"
            progress={{interpolate([24, 48], [0, 1], {{ easing: Easing.easeOutCubic }})}}
          />
        </FlexBox>
      </SceneSlide>

      {{/* SCENE 2 — Machined 3D PBR Mechanical Cutaway + Ballistic Sparks */}}
      <SceneSlide
        id="s02_mechanical_detail"
        durationFrames={{{scene_dur}}}
        overlapPrevFrames={{{overlap}}}
        transition={{Transition.whipPanLeft}}
        audioTransition={{audioTransition({{
          filterSweep: FilterSweep.lowPassOpen,
          sweepDurSec: 0.65,
        }})}}
        bgColor="#09080A"
        meta={{{{
          title: "Precision & Friction",
          beat: "Detail",
          speaker: "Narrator",
          narration: "Under real load, machined steel and sparks expose what ordinary blueprints hide.",
          camera_notes: "Orbit machined lathe-turned PBR clutch disc with radial_metal maps, IBL reflections & ballistic sparks.",
          status: "draft",
          preview_frames: [{p0}, {p1}, {p2}],
        }}}}
        cinema={{{{
          ambient_color: "#2E262A",
          ambient_strength: 0.24,
          fog_color: "#09080A",
          fog_density: 0.05,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.25,
          camera: {{
            position: [
              interpolate([0, {last_f}], [-1.2, 1.1], {{ easing: Easing.easeInOutCubic }}),
              interpolate([0, {last_f}], [1.35, 0.85], {{ easing: Easing.easeInOutCubic }}),
              interpolate([0, {last_f}], [{cam_z_2}, {cam_z_2_end}], {{ easing: Easing.easeOutCubic }}),
            ],
            target: [0.0, 0.0, 0.0],
            fov_deg: 40,
            focus_distance: {cam_z_2_focus},
            aperture: 0.30,
            shake_amp: 0.012,
            shake_freq: 3.0,
          }},
          lights: [
            {{ position: [3.2, 4.0, 4.0], color: "#FFFFFF", intensity: 4.6 }},
            {{ position: [-3.4, -1.4, 2.6], color: "#FF6024", intensity: 4.8 }},
            {{ position: [0.0, 2.4, -3.2], color: "#88B4FF", intensity: 2.4 }},
          ],
          post_fx: {{
            dof_enabled: true,
            dof_max_blur: 12.0,
            motion_blur_shutter: 0.42,
            bloom_threshold: 0.82,
            bloom_intensity: 0.62,
            vignette: 0.45,
            film_grain: 0.032,
            exposure: 1.06,
            contrast: 1.09,
            saturation: 1.04,
            warmth: 0.08,
            chromatic_aberration: 0.14,
            ssao_strength: 0.45,
            ssao_radius: 0.28,
          }},
          objects: [
            {{
              id: "hero_machined_disc",
              type: "disc3d",
              outer_radius: 1.32,
              inner_radius: 0.34,
              thickness: 0.15,
              slots: 6,
              segments: 48,
              transform: {{
                position: [0.0, 0.0, 0.0],
                rotation_deg: [78, 0, interpolate([0, {last_f}], [0, 320])],
              }},
              material: {{
                texture: ProceduralTex.radialMetal,
                color: "#DCE4EC",
                metallic: 0.94,
                roughness: 0.22,
                rim_color: "#FF9852",
                rim_strength: 0.75,
              }},
            }},
            {{
              id: "drive_gear",
              type: "gear3d",
              outer_radius: 0.72,
              inner_radius: 0.24,
              thickness: 0.14,
              teeth: 16,
              transform: {{
                position: [0.0, -0.58, 0.0],
                rotation_deg: [78, 0, interpolate([0, {last_f}], [0, -240])],
              }},
              material: {{
                texture: ProceduralTex.radialMetal,
                color: "#F0BE59",
                metallic: 0.88,
                roughness: 0.26,
              }},
            }},
            {{
              id: "ballistic_sparks",
              type: "spark_emitter3d",
              count: 44,
              radius: 1.25,
              speed: 1.75,
              streak_length: 0.28,
              seed: 2026,
              transform: {{ position: [0.0, 0.0, 0.0], rotation_deg: [78, 0, 0] }},
              material: {{
                texture: ProceduralTex.sparkStreak,
                emissive: "#FF7B24",
                emissive_strength: 3.8,
              }},
            }},
          ],
        }}}}
      >
        <FlexBox
          style={{{{
            width: {width},
            height: {height},
            padding: {pad},
            justifyContent: "space_between",
            alignItems: "center",
          }}}}
        >
          <Text
            text="MACHINED 3D CUTAWAY · HDRI IBL + SSAO"
            fontFamily="mono"
            fontWeight="bold"
            fontSize={{{kicker_size}}}
            letterSpacing={{3}}
            color="#FF9248"
            opacity={{interpolate([6, 20], [0, 0.94])}}
          />
          <Rect
            fill="#0A0A0CD4"
            stroke="#FF6A2B"
            strokeWidth={{2}}
            borderRadius={{8}}
            style={{{{ padding: [14, 28] }}}}
            opacity={{interpolate([16, 30], [0, 1])}}
          >
            <Text
              text="[  REPLACE WITH YOUR HERO PROP OR .GLB  ]"
              fontFamily="mono"
              fontWeight="bold"
              fontSize={{{callout_size}}}
              letterSpacing={{2}}
              color="#FFF6EC"
            />
          </Rect>
        </FlexBox>
      </SceneSlide>

      {{/* SCENE 3 — Finale Title Card */}}
      <SceneSlide
        id="s03_finale_card"
        durationFrames={{{scene_dur}}}
        overlapPrevFrames={{{overlap}}}
        transition={{Transition.anamorphicStreakWipe}}
        audioTransition={{audioTransition({{
          filterSweep: FilterSweep.highPassOpen,
          sweepDurSec: 0.55,
        }})}}
        grade={{cinemaGrade({{ look: Look.kodak500T, anamorphicFlare: 0.42, halation: 0.78 }})}}
        bgColor="#090A0E"
        meta={{{{
          title: {finale_title_js},
          beat: "Resolution",
          speaker: "Narrator",
          narration: "Built end to end in Video Cortex, ready for your archival plates and voice cast.",
          camera_notes: "Smooth push toward archival topo plate and rotating machined emblem.",
          status: "draft",
          preview_frames: [{p0}, {p1}, {p2}],
        }}}}
        cinema={{{{
          ambient_color: "#242834",
          ambient_strength: 0.28,
          fog_color: "#090A0E",
          fog_density: 0.035,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.15,
          camera: {{
            position: [0.0, 0.0, interpolate([0, {last_f}], [4.4, 3.2], {{ easing: Easing.easeOutCubic }})],
            target: [0.0, 0.0, -2.5],
            fov_deg: 42,
            focus_distance: 3.8,
            aperture: 0.35,
            shake_amp: 0.008,
            shake_freq: 2.0,
          }},
          lights: [
            {{ position: [2.4, 2.8, 2.2], color: "#FFF2DE", intensity: 4.8 }},
            {{ position: [-2.6, -1.2, 1.5], color: "#FF5A36", intensity: 3.4 }},
            {{ position: [0.0, 1.6, -1.2], color: "#FFD88A", intensity: 3.2 }},
          ],
          post_fx: {{
            dof_enabled: true,
            dof_max_blur: 12.0,
            motion_blur_shutter: 0.35,
            bloom_threshold: 0.80,
            bloom_intensity: 0.52,
            vignette: 0.44,
            film_grain: 0.034,
            exposure: 1.06,
            contrast: 1.08,
            saturation: 1.02,
            warmth: 0.10,
            chromatic_aberration: 0.12,
            ssao_strength: 0.45,
            ssao_radius: 0.28,
          }},
          objects: [
            {{
              id: "topo_backdrop",
              type: "plane3d",
              width: 5.4,
              height: 5.4,
              transform: {{ position: [0.0, 0.0, -2.6], rotation_deg: [-6, 0, 3] }},
              material: {{
                texture: ProceduralTex.topoMap,
                color: "#F5E9D3",
                roughness: 0.78,
              }},
            }},
            {{
              id: "emblem_gear",
              type: "gear3d",
              outer_radius: 0.95,
              inner_radius: 0.34,
              thickness: 0.18,
              teeth: 18,
              transform: {{
                position: [0.0, -0.05, -1.75],
                rotation_deg: [12, 0, interpolate([0, {last_f}], [0, -180])],
              }},
              material: {{
                texture: ProceduralTex.radialMetal,
                color: "#F5C458",
                metallic: 0.86,
                roughness: 0.25,
                rim_color: "#FFF4CC",
                rim_strength: 1.0,
              }},
            }},
          ],
        }}}}
      >
        <FlexBox
          style={{{{
            width: {width},
            height: {height},
            padding: {pad},
            justifyContent: "end",
            alignItems: "center",
          }}}}
        >
          <Rect
            fill="#0D0C0EE0"
            stroke="#F5B84166"
            strokeWidth={{1.5}}
            borderRadius={{12}}
            style={{{{ padding: [22, 34], alignItems: "center", gap: 12 }}}}
            opacity={{interpolate([12, 28], [0, 1])}}
          >
            <Text
              text={{TITLE_UPPER}}
              fontFamily="sans"
              fontWeight="extrabold"
              fontSize={{{finale_size}}}
              letterSpacing={{3}}
              color="#FFFFFF"
              align="center"
              transform={{{{ translateY: spring({{ from: 22, to: 0, startFrame: 12, stiffness: 170, damping: 18 }}) }}}}
            />
            <Text
              text="VIDEO CORTEX · RUST VULKAN PBR + VIZVIM 500T"
              fontFamily="mono"
              fontWeight="semibold"
              fontSize={{19}}
              letterSpacing={{2}}
              color="#F5C06B"
            />
          </Rect>
        </FlexBox>
      </SceneSlide>
    </Film>
  );
}}
"##,
        s2_spark = ((s2_t + 0.35) * 100.0).round() / 100.0,
        cam_z_1_end = ((cam_z_1 - 0.85) * 100.0).round() / 100.0,
        cam_z_1_f0 = ((cam_z_1 - 0.2) * 100.0).round() / 100.0,
        cam_z_1_f1 = ((cam_z_1 - 1.3) * 100.0).round() / 100.0,
        cam_z_2_end = ((cam_z_2 - 0.9) * 100.0).round() / 100.0,
        cam_z_2_focus = ((cam_z_2 - 0.5) * 100.0).round() / 100.0,
    ))
}

fn build_readme(title: &str, aspect: &str, width: u32, height: u32, fps: u32) -> String {
    format!(
        r##"# {title}

Starter Video Cortex documentary / motion-graphics project ({aspect} · `{width}x{height}` @ `{fps}fps`).

## Workspace Layout

- `cast_script.json` — Multi-character narration & dialogue script (`voice_cast.py` compatible).
- `film.jsx` — Declarative React/JSX film source using `vello-motion/bridge/dsl.mjs` helpers.
- `film.json` — Self-contained `FilmIr` ready to validate, storyboard, and GPU-render immediately (`procedural://hdri_workshop` IBL, 4x MSAA PBR, Contact SSAO `0.45`, Vizvim `kodak_500t`, GPU transitions, and procedural score).
- `assets/` — Place local `.glb` props, `.hdr` IBL maps, `.mp4`/`.mov` B-roll clips, and archival plates here.
- `moodboard/` — Pre-production visual references and look specimen sheets.
- `storyboard/` — Generated keyframe contact sheets, animatic stills, and `direction.json` overrides.

## Quickstart Workflow

```bash
# 1. Validate starter Film IR (CPU-only, checks schema, layout & trust gate)
video-cortex validate --ir film.json

# 2. Generate a fast Visual Storyboard (contact sheet + interactive Direction UI)
video-cortex storyboard --ir film.json --out-dir storyboard --title "{title}"

# 3. Launch the unified Live Production Studio (Moodboard + Storyboard + GPU Render)
video-cortex studio --project-dir . --ir film.json --title "{title}"

# 4. Synthesize multi-character voiceover stems + word-level timeline.json
python3 /path/to/video-cortex/plugin/tools/voice_cast.py \
  --script cast_script.json --out-dir voice --placeholder

# 5. Recompile film.jsx -> film.json after editing scenes
node /path/to/video-cortex/crates/vello-motion/bridge/tsx_to_ir.mjs \
  --in film.jsx --out film.json

# 6. Render final MP4 on headless Vulkan + NVENC
video-cortex render --ir film.json --out render.mp4
```
"##
    )
}

/// Bootstrap a complete Video Cortex project directory with starter script, JSX, Film IR,
/// workspace folders (`assets/`, `moodboard/`, `storyboard/`), and `README.md`.
pub fn scaffold_project(cfg: &ScaffoldConfig) -> Result<ScaffoldReport> {
    if cfg.fps == 0 || cfg.fps > 120 {
        bail!("Invalid fps {} (expected 1..=120)", cfg.fps);
    }
    let (width, height, aspect_norm) = resolve_aspect(&cfg.aspect)?;
    let title = {
        let t = cfg.title.trim();
        if t.is_empty() {
            "Untitled Documentary"
        } else {
            t
        }
    };

    let project_dir = cfg.out_dir.clone();
    fs::create_dir_all(&project_dir)
        .with_context(|| format!("Failed creating project directory {}", project_dir.display()))?;

    for sub in ["assets", "moodboard", "storyboard"] {
        let dir = project_dir.join(sub);
        fs::create_dir_all(&dir)
            .with_context(|| format!("Failed creating workspace directory {}", dir.display()))?;
    }

    let mut created_files = Vec::with_capacity(4);

    let cast_path = project_dir.join("cast_script.json");
    let cast_json = serde_json::to_string_pretty(&build_cast_script(title, width, height, cfg.fps))? + "\n";
    fs::write(&cast_path, cast_json)
        .with_context(|| format!("Failed writing {}", cast_path.display()))?;
    created_files.push(cast_path);

    let jsx_path = project_dir.join("film.jsx");
    let jsx_src = build_starter_film_jsx(title, aspect_norm, width, height, cfg.fps)?;
    fs::write(&jsx_path, jsx_src)
        .with_context(|| format!("Failed writing {}", jsx_path.display()))?;
    created_files.push(jsx_path);

    let ir_path = project_dir.join("film.json");
    let ir_json = serde_json::to_string_pretty(&build_starter_film_ir(title, width, height, cfg.fps))? + "\n";
    fs::write(&ir_path, ir_json)
        .with_context(|| format!("Failed writing {}", ir_path.display()))?;
    created_files.push(ir_path);

    let readme_path = project_dir.join("README.md");
    let readme_src = build_readme(title, aspect_norm, width, height, cfg.fps);
    fs::write(&readme_path, readme_src)
        .with_context(|| format!("Failed writing {}", readme_path.display()))?;
    created_files.push(readme_path);

    Ok(ScaffoldReport {
        project_dir,
        created_files,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cowrie_bundle::{BundleTrust, enforce_bundle_trust_gate};
    use crate::timeline::{CompiledFilmTimeline, FilmIr};
    use std::collections::BTreeMap;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn unique_tmp_dir(tag: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        PathBuf::from(format!("/var/tmp/vc-scaffold-test-{tag}-{nanos}"))
    }

    #[test]
    fn scaffold_project_9_16_generates_valid_self_contained_workspace() {
        let out_dir = unique_tmp_dir("portrait");
        let cfg = ScaffoldConfig {
            out_dir: out_dir.clone(),
            title: "Modena 1963".to_string(),
            aspect: "9:16".to_string(),
            fps: 30,
        };
        let report = scaffold_project(&cfg).expect("scaffold 9:16 project");
        assert_eq!(report.project_dir, out_dir);
        assert_eq!(report.created_files.len(), 4);

        for sub in ["assets", "moodboard", "storyboard"] {
            assert!(out_dir.join(sub).is_dir(), "expected dir {sub}/");
        }
        for name in ["cast_script.json", "film.jsx", "film.json", "README.md"] {
            assert!(out_dir.join(name).is_file(), "expected file {name}");
        }

        // Verify film.json deserializes cleanly into FilmIr, compiles timeline, & passes untrusted Cowrie gate
        let raw_ir = fs::read_to_string(out_dir.join("film.json")).expect("read film.json");
        let val: Value = serde_json::from_str(&raw_ir).expect("parse film.json");
        enforce_bundle_trust_gate(&val, &BTreeMap::new(), BundleTrust::untrusted())
            .expect("starter film.json must pass untrusted Cowrie trust gate");

        let film: FilmIr = serde_json::from_value(val).expect("deserialize FilmIr");
        assert_eq!((film.width, film.height, film.fps), (1080, 1920, 30));
        assert_eq!(film.scenes.len(), 3);
        let compiled = CompiledFilmTimeline::compile(&film).expect("compile timeline");
        assert!(compiled.total_frames > 200);

        for entry in &film.scenes {
            let cinema = entry.scene.cinema.as_ref().expect("scene cinema config");
            assert_eq!(cinema.env_hdri.as_deref(), Some("procedural://hdri_workshop"));
            assert!((cinema.post_fx.ssao_strength - 0.45).abs() < 1e-6);
        }

        // Verify cast_script.json lines align 1:1 with FilmIr scene IDs
        let cast_val: Value =
            serde_json::from_str(&fs::read_to_string(out_dir.join("cast_script.json")).unwrap())
                .expect("parse cast_script.json");
        let lines = cast_val["lines"].as_array().expect("lines array");
        assert_eq!(lines.len(), film.scenes.len());
        for (line, entry) in lines.iter().zip(film.scenes.iter()) {
            assert_eq!(line["scene_id"].as_str(), Some(entry.id.as_str()));
        }

        let _ = fs::remove_dir_all(&out_dir);
    }

    #[test]
    fn scaffold_project_16_9_escapes_title_and_rejects_invalid_inputs() {
        let out_dir = unique_tmp_dir("landscape");
        let cfg = ScaffoldConfig {
            out_dir: out_dir.clone(),
            title: "The \"Steel\" Story — Part 1".to_string(),
            aspect: "16:9".to_string(),
            fps: 24,
        };
        scaffold_project(&cfg).expect("scaffold 16:9 project");
        let film: FilmIr =
            serde_json::from_str(&fs::read_to_string(out_dir.join("film.json")).unwrap())
                .expect("deserialize 16:9 FilmIr");
        assert_eq!((film.width, film.height, film.fps), (1920, 1080, 24));
        let _ = fs::remove_dir_all(&out_dir);

        assert!(
            scaffold_project(&ScaffoldConfig {
                out_dir: unique_tmp_dir("bad-aspect"),
                title: "Bad".to_string(),
                aspect: "21:9".to_string(),
                fps: 30,
            })
            .is_err()
        );
        assert!(
            scaffold_project(&ScaffoldConfig {
                out_dir: unique_tmp_dir("bad-fps"),
                title: "Bad".to_string(),
                aspect: "9:16".to_string(),
                fps: 0,
            })
            .is_err()
        );
    }
}
