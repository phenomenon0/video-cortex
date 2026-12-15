//! Visual Storyboard Generator & Early Direction Override Engine.
//!
//! Renders representative key frames (Entry / Hero / Exit) per scene using the exact
//! headless Vulkan GPU pipeline in milliseconds, stitches a labeled contact sheet PNG,
//! outputs a structured `storyboard.json` manifest, and embeds everything into a
//! self-contained Notion-calm interactive Visual Storyboard & Direction Studio HTML app.

use crate::anim::eval_anim;
use crate::assets::AssetLibrary;
use crate::audio::{AudioTransitionSpec, FilterSweepKind, SfxKind, VoiceTrackSpec};
use crate::catalog::build_engine_catalog;
use crate::cinema3d::Camera3D;
use crate::fonts::FontLibrary;
use crate::gpu::{CinemaSliceSubmission, HeadlessGpu};
use crate::grade::{AspectMatte, CinemaGradeConfig, FilmGauge, FilmStock, resolve_grade};
use crate::ir::{
    AnimValue, ArchiveCredit, Easing, InterpolateConfig, Keyframe, Node, NodeKind, SceneMeta,
};
use crate::output::write_png_rgba;
use crate::render::append_frame_scene_with_assets;
use crate::timeline::{CompiledFilmTimeline, FilmIr, FilmSceneEntry, StaticBackdropCache, TransitionKind};
use anyhow::{Context, Result, bail};
use base64::Engine;
use image::{ImageBuffer, Rgba, imageops};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::time::Instant;
use vello::{AaConfig, Scene};

const STORYBOARD_HTML_TEMPLATE: &str = include_str!("storyboard_ui.html");

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StoryboardFramePreview {
    pub label: String,
    pub local_frame: u32,
    pub global_frame: u32,
    pub png_file: String,
    pub data_uri: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StoryboardSfxCue {
    pub time_sec: f64,
    pub kind: String,
    pub gain: f32,
    pub pan: f32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StoryboardSceneEntry {
    pub index: usize,
    pub id: String,
    pub title: String,
    pub beat: String,
    pub speaker: Option<String>,
    pub narration: String,
    pub camera_notes: String,
    pub director_notes: String,
    pub status: String,
    pub start_frame: u32,
    pub end_frame: u32,
    pub duration_frames: u32,
    pub start_sec: f64,
    pub duration_sec: f64,
    pub overlap_prev_frames: u32,
    pub transition: TransitionKind,
    pub has_cinema: bool,
    pub camera_fov: Option<f64>,
    pub focus_distance: Option<f64>,
    pub aperture: Option<f64>,
    pub warmth: Option<f64>,
    pub film_grain: Option<f64>,
    pub vignette: Option<f64>,
    pub bloom_intensity: Option<f64>,
    pub look: Option<String>,
    pub film_stock: Option<FilmStock>,
    pub film_gauge: Option<FilmGauge>,
    pub halation: Option<f32>,
    pub grade_grain: Option<f32>,
    pub lut_path: Option<String>,
    pub aspect_matte: Option<AspectMatte>,
    pub audio_transition: Option<AudioTransitionSpec>,
    #[serde(default)]
    pub voice_wav: Option<String>,
    #[serde(default)]
    pub voice_start_sec: Option<f64>,
    #[serde(default)]
    pub kicker: Option<String>,
    #[serde(default)]
    pub headline: Option<String>,
    #[serde(default)]
    pub subline: Option<String>,
    pub sfx_cues: Vec<StoryboardSfxCue>,
    pub sources: Vec<ArchiveCredit>,
    pub frames: Vec<StoryboardFramePreview>,
}

#[derive(Debug, Clone, Serialize)]
pub struct StoryboardCatalogOption {
    pub id: String,
    pub name: String,
    pub category: String,
    pub summary: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub default_overlap_frames: Option<u32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub auto_sfx: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct StoryboardManifest {
    pub version: u32,
    pub title: String,
    pub width: u32,
    pub height: u32,
    pub preview_width: u32,
    pub preview_height: u32,
    pub fps: u32,
    pub total_frames: u32,
    pub total_duration_sec: f64,
    pub preview_render_ms: u64,
    pub film_look: Option<String>,
    pub available_looks: Vec<StoryboardCatalogOption>,
    pub available_transitions: Vec<StoryboardCatalogOption>,
    pub scenes: Vec<StoryboardSceneEntry>,
}

/// Direction overrides exported from the Visual Storyboard UI (`direction.json`) or authored by a human/agent.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct DirectionOverrides {
    #[serde(default)]
    pub version: u32,
    #[serde(default)]
    pub film_title: Option<String>,
    #[serde(default)]
    pub scene_order: Vec<String>,
    #[serde(default)]
    pub scenes: Vec<SceneDirectionOverride>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SceneDirectionOverride {
    pub id: String,
    #[serde(default)]
    pub status: Option<String>,
    #[serde(default)]
    pub director_notes: Option<String>,
    #[serde(default)]
    pub narration: Option<String>,
    #[serde(default)]
    pub duration_frames: Option<u32>,
    #[serde(default)]
    pub transition: Option<TransitionKind>,
    #[serde(default)]
    pub overlap_prev_frames: Option<u32>,
    #[serde(default)]
    pub fov_deg: Option<f64>,
    #[serde(default)]
    pub focus_distance: Option<f64>,
    #[serde(default)]
    pub aperture: Option<f64>,
    #[serde(default)]
    pub warmth: Option<f64>,
    #[serde(default)]
    pub film_grain: Option<f64>,
    #[serde(default)]
    pub vignette: Option<f64>,
    #[serde(default)]
    pub bloom_intensity: Option<f64>,
    #[serde(default)]
    pub look: Option<String>,
    #[serde(default)]
    pub film_stock: Option<FilmStock>,
    #[serde(default)]
    pub film_gauge: Option<FilmGauge>,
    #[serde(default)]
    pub halation: Option<f32>,
    #[serde(default)]
    pub grade_grain: Option<f32>,
    #[serde(default)]
    pub lut_path: Option<String>,
    #[serde(default)]
    pub aspect_matte: Option<AspectMatte>,
    #[serde(default)]
    pub j_cut_sec: Option<f64>,
    #[serde(default)]
    pub l_cut_sec: Option<f64>,
    #[serde(default)]
    pub filter_sweep: Option<FilterSweepKind>,
    #[serde(default)]
    pub reverse_reverb: Option<bool>,
    #[serde(default)]
    pub tape_stop: Option<bool>,
    #[serde(default)]
    pub auto_sfx: Option<bool>,
    #[serde(default)]
    pub kicker: Option<String>,
    #[serde(default)]
    pub headline: Option<String>,
    #[serde(default)]
    pub subline: Option<String>,
    #[serde(default)]
    pub cam_yaw_offset_deg: Option<f64>,
    #[serde(default)]
    pub cam_pitch_offset_deg: Option<f64>,
    #[serde(default)]
    pub cam_zoom_mul: Option<f64>,
}

#[derive(Debug, Clone)]
pub struct StoryboardConfig {
    pub title: String,
    pub out_dir: PathBuf,
    pub preview_width: u32,
    pub frames_per_scene: usize,
    pub sheet_path: Option<PathBuf>,
    pub html_path: Option<PathBuf>,
    pub aa_config: AaConfig,
}

#[derive(Debug, Clone)]
pub struct StoryboardReport {
    pub manifest_path: PathBuf,
    pub html_path: PathBuf,
    pub sheet_path: PathBuf,
    pub scenes_count: usize,
    pub keyframes_rendered: usize,
    pub elapsed_ms: u64,
}

fn sfx_kind_label(kind: &SfxKind) -> String {
    match kind {
        SfxKind::PaperSwish => "PaperSwish".to_string(),
        SfxKind::StampThud => "StampThud".to_string(),
        SfxKind::LaserSlice => "LaserSlice".to_string(),
        SfxKind::Chime { freq_hz, .. } => format!("Chime({freq_hz:.0}Hz)"),
        SfxKind::BitCascade { .. } => "BitCascade".to_string(),
        SfxKind::SonarPing { freq_hz } => format!("SonarPing({freq_hz:.0}Hz)"),
        SfxKind::MetallicImpact { material, .. } => format!("MetallicImpact({material:?})"),
        SfxKind::CoinDrop { bounces, .. } => format!("CoinDrop({bounces}x)"),
        SfxKind::DoorSlam { .. } => "DoorSlam".to_string(),
        SfxKind::MechanicalRatchet { clicks, .. } => format!("MechanicalRatchet({clicks}x)"),
        SfxKind::WhipWhoosh { .. } => "WhipWhoosh".to_string(),
        SfxKind::EngineRev { cylinders, peak_rpm, .. } => {
            format!("EngineRev(V{cylinders} {peak_rpm:.0}rpm)")
        }
        SfxKind::TensionRiser { dur_s, .. } => format!("TensionRiser({dur_s:.1}s)"),
        SfxKind::SubDrop { .. } => "SubDrop".to_string(),
        SfxKind::PaperSnap { .. } => "PaperSnap".to_string(),
        SfxKind::SparkCrackle { .. } => "SparkCrackle".to_string(),
    }
}

fn collect_text_nodes<'a>(nodes: &'a [Node], out: &mut Vec<&'a str>) {
    for node in nodes {
        match &node.kind {
            NodeKind::Text { text, counter, .. } => {
                if !(counter.is_some() && text.is_empty()) {
                    out.push(text.as_str());
                }
            }
            NodeKind::FlexBox { children, .. } | NodeKind::Rect { children, .. } => {
                collect_text_nodes(children, out);
            }
            _ => {}
        }
    }
}

fn collect_text_nodes_mut<'a>(nodes: &'a mut [Node], out: &mut Vec<&'a mut String>) {
    for node in nodes {
        match &mut node.kind {
            NodeKind::Text { text, counter, .. } => {
                if !(counter.is_some() && text.is_empty()) {
                    out.push(text);
                }
            }
            NodeKind::FlexBox { children, .. } | NodeKind::Rect { children, .. } => {
                collect_text_nodes_mut(children, out);
            }
            _ => {}
        }
    }
}

/// Extract editable 2D overlay text `(kicker, headline, subline)` from the first 1–3 `NodeKind::Text` nodes.
pub fn extract_scene_overlay_text(
    nodes: &[Node],
) -> (Option<String>, Option<String>, Option<String>) {
    let mut texts = Vec::new();
    collect_text_nodes(nodes, &mut texts);
    match texts.as_slice() {
        [] => (None, None, None),
        [t0] => (None, Some((*t0).to_string()), None),
        [t0, t1] => (Some((*t0).to_string()), Some((*t1).to_string()), None),
        [t0, t1, t2, ..] => (
            Some((*t0).to_string()),
            Some((*t1).to_string()),
            Some((*t2).to_string()),
        ),
    }
}

fn non_empty_override(opt: &Option<String>) -> Option<&str> {
    opt.as_deref().filter(|s| !s.trim().is_empty())
}

fn apply_scene_overlay_text(
    nodes: &mut [Node],
    kicker: &Option<String>,
    headline: &Option<String>,
    subline: &Option<String>,
) {
    let k = non_empty_override(kicker);
    let h = non_empty_override(headline);
    let s = non_empty_override(subline);
    if k.is_none() && h.is_none() && s.is_none() {
        return;
    }
    let mut texts = Vec::new();
    collect_text_nodes_mut(nodes, &mut texts);
    match texts.len() {
        0 => {}
        1 => {
            if let Some(val) = h.or(k) {
                *texts[0] = val.to_string();
            }
        }
        2 => {
            if let Some(val) = k {
                *texts[0] = val.to_string();
            }
            if let Some(val) = h {
                *texts[1] = val.to_string();
            }
        }
        _ => {
            if let Some(val) = k {
                *texts[0] = val.to_string();
            }
            if let Some(val) = h {
                *texts[1] = val.to_string();
            }
            if let Some(val) = s {
                *texts[2] = val.to_string();
            }
        }
    }
}

/// Spherical orbit of camera `pos` around `target` in right-handed Y-up space.
/// - `yaw_offset_deg`: azimuth offset around +Y (positive rotates +Z toward +X).
/// - `pitch_offset_deg`: elevation offset clamped safely within `[-85°, +85°]`.
/// - `zoom_mul`: framing magnification (`> 1.0` pushes closer via `r / zoom_mul`, `< 1.0` pulls wider).
pub fn orbit_camera_point(
    pos: [f64; 3],
    target: [f64; 3],
    yaw_offset_deg: f64,
    pitch_offset_deg: f64,
    zoom_mul: f64,
) -> [f64; 3] {
    let dx = pos[0] - target[0];
    let dy = pos[1] - target[1];
    let dz = pos[2] - target[2];
    let r = (dx * dx + dy * dy + dz * dz).sqrt();
    if !r.is_finite() || r < 1e-6 {
        return pos;
    }
    let r_xz = (dx * dx + dz * dz).sqrt();
    let yaw = dx.atan2(dz);
    let pitch = dy.atan2(r_xz);

    let yaw_rad = if yaw_offset_deg.is_finite() {
        yaw_offset_deg.clamp(-180.0, 180.0).to_radians()
    } else {
        0.0
    };
    let pitch_rad = if pitch_offset_deg.is_finite() {
        pitch_offset_deg.clamp(-80.0, 80.0).to_radians()
    } else {
        0.0
    };
    let zoom = if zoom_mul.is_finite() && zoom_mul > 0.0 {
        zoom_mul.clamp(0.25, 4.0)
    } else {
        1.0
    };

    let max_pitch = 85.0_f64.to_radians();
    let new_yaw = yaw + yaw_rad;
    let new_pitch = (pitch + pitch_rad).clamp(-max_pitch, max_pitch);
    let new_r = (r / zoom).max(0.15);

    let new_r_xz = new_r * new_pitch.cos();
    [
        target[0] + new_r_xz * new_yaw.sin(),
        target[1] + new_r * new_pitch.sin(),
        target[2] + new_r_xz * new_yaw.cos(),
    ]
}

fn eval_vec3(track: &[AnimValue; 3], frame: f64, fps: f64) -> [f64; 3] {
    [
        eval_anim(&track[0], frame, fps),
        eval_anim(&track[1], frame, fps),
        eval_anim(&track[2], frame, fps),
    ]
}

fn dedup_sorted_frames(frames: &mut Vec<f64>) {
    frames.retain(|f| f.is_finite());
    frames.sort_by(f64::total_cmp);
    let mut out: Vec<f64> = Vec::with_capacity(frames.len());
    for f in frames.drain(..) {
        if out.last().is_none_or(|&prev| (f - prev).abs() > 1e-5) {
            out.push(f);
        }
    }
    *frames = out;
}

fn keyframe_easing_at(val: &AnimValue, frame: f64) -> Easing {
    match val {
        AnimValue::Keyframes { keyframes } => {
            if let Some(exact) = keyframes.iter().find(|k| (k.frame - frame).abs() <= 1e-5) {
                return exact.easing;
            }
            keyframes
                .iter()
                .rev()
                .find(|k| k.frame <= frame)
                .or_else(|| keyframes.first())
                .map(|k| k.easing)
                .unwrap_or(Easing::Linear)
        }
        AnimValue::Interpolate(cfg) => cfg.easing,
        _ => Easing::Linear,
    }
}

fn apply_camera_orbit_offset(
    cam: &mut Camera3D,
    yaw_offset_deg: f64,
    pitch_offset_deg: f64,
    zoom_mul: f64,
    duration_frames: u32,
    fps: f64,
) {
    let yaw = if yaw_offset_deg.is_finite() { yaw_offset_deg } else { 0.0 };
    let pitch = if pitch_offset_deg.is_finite() { pitch_offset_deg } else { 0.0 };
    let zoom = if zoom_mul.is_finite() && zoom_mul > 0.0 {
        zoom_mul
    } else {
        1.0
    };
    if yaw.abs() < 1e-6 && pitch.abs() < 1e-6 && (zoom - 1.0).abs() < 1e-6 {
        return;
    }

    let dur_f = duration_frames.max(1) as f64;

    // Case 1: All three camera position channels are Constant.
    if let [AnimValue::Constant(px), AnimValue::Constant(py), AnimValue::Constant(pz)] =
        cam.position
    {
        let tgt = eval_vec3(&cam.target, dur_f * 0.5, fps);
        let np = orbit_camera_point([px, py, pz], tgt, yaw, pitch, zoom);
        cam.position = [
            AnimValue::Constant(np[0]),
            AnimValue::Constant(np[1]),
            AnimValue::Constant(np[2]),
        ];
        return;
    }

    // Case 2: All channels are Spring or Constant (at least one Spring).
    let all_spring_or_const = cam
        .position
        .iter()
        .all(|v| matches!(v, AnimValue::Spring { .. } | AnimValue::Constant(_)));
    if all_spring_or_const {
        if let Some(template) = cam.position.iter().find_map(|v| match v {
            AnimValue::Spring { spring } => Some(spring.clone()),
            _ => None,
        }) {
            let p0 = [
                match &cam.position[0] {
                    AnimValue::Spring { spring } => spring.from,
                    AnimValue::Constant(v) => *v,
                    _ => 0.0,
                },
                match &cam.position[1] {
                    AnimValue::Spring { spring } => spring.from,
                    AnimValue::Constant(v) => *v,
                    _ => 0.0,
                },
                match &cam.position[2] {
                    AnimValue::Spring { spring } => spring.from,
                    AnimValue::Constant(v) => *v,
                    _ => 0.0,
                },
            ];
            let p1 = [
                match &cam.position[0] {
                    AnimValue::Spring { spring } => spring.to,
                    AnimValue::Constant(v) => *v,
                    _ => 0.0,
                },
                match &cam.position[1] {
                    AnimValue::Spring { spring } => spring.to,
                    AnimValue::Constant(v) => *v,
                    _ => 0.0,
                },
                match &cam.position[2] {
                    AnimValue::Spring { spring } => spring.to,
                    AnimValue::Constant(v) => *v,
                    _ => 0.0,
                },
            ];
            let t0 = eval_vec3(&cam.target, template.start_frame, fps);
            let t1 = eval_vec3(&cam.target, dur_f, fps);
            let n0 = orbit_camera_point(p0, t0, yaw, pitch, zoom);
            let n1 = orbit_camera_point(p1, t1, yaw, pitch, zoom);
            for i in 0..3 {
                match &mut cam.position[i] {
                    AnimValue::Spring { spring } => {
                        spring.from = n0[i];
                        spring.to = n1[i];
                    }
                    AnimValue::Constant(_) => {
                        if (n0[i] - n1[i]).abs() < 1e-6 {
                            cam.position[i] = AnimValue::Constant(n0[i]);
                        } else {
                            let mut sp = template.clone();
                            sp.from = n0[i];
                            sp.to = n1[i];
                            cam.position[i] = AnimValue::Spring { spring: sp };
                        }
                    }
                    _ => {}
                }
            }
            return;
        }
    }

    // Case 3: All channels are Interpolate or Constant (at least one Interpolate).
    let all_interp_or_const = cam
        .position
        .iter()
        .all(|v| matches!(v, AnimValue::Interpolate(_) | AnimValue::Constant(_)));
    if all_interp_or_const {
        let mut frames = Vec::new();
        let mut default_easing = Easing::Linear;
        let mut default_clamp = true;
        for v in &cam.position {
            if let AnimValue::Interpolate(cfg) = v {
                frames.extend_from_slice(&cfg.input);
                default_easing = cfg.easing;
                default_clamp = cfg.clamp;
            }
        }
        dedup_sorted_frames(&mut frames);
        if frames.is_empty() {
            frames = vec![0.0, dur_f];
        }
        let samples: Vec<[f64; 3]> = frames
            .iter()
            .map(|&f| {
                let p = eval_vec3(&cam.position, f, fps);
                let t = eval_vec3(&cam.target, f, fps);
                orbit_camera_point(p, t, yaw, pitch, zoom)
            })
            .collect();
        for i in 0..3 {
            let (easing, clamp, was_const) = match &cam.position[i] {
                AnimValue::Interpolate(cfg) => (cfg.easing, cfg.clamp, false),
                _ => (default_easing, default_clamp, true),
            };
            let output: Vec<f64> = samples.iter().map(|s| s[i]).collect();
            if was_const && output.iter().all(|&v| (v - output[0]).abs() < 1e-6) {
                cam.position[i] = AnimValue::Constant(output[0]);
            } else {
                cam.position[i] = AnimValue::Interpolate(InterpolateConfig {
                    input: frames.clone(),
                    output,
                    easing,
                    clamp,
                });
            }
        }
        return;
    }

    // Case 4: Keyframes (and mixed tracks) — preserve exact keyframe timestamps and easings.
    let mut frames = Vec::new();
    for v in &cam.position {
        match v {
            AnimValue::Keyframes { keyframes } => {
                frames.extend(keyframes.iter().map(|k| k.frame));
            }
            AnimValue::Interpolate(cfg) => {
                frames.extend_from_slice(&cfg.input);
            }
            _ => {}
        }
    }
    dedup_sorted_frames(&mut frames);
    if frames.is_empty() {
        frames = vec![0.0, dur_f];
    }
    let samples: Vec<[f64; 3]> = frames
        .iter()
        .map(|&f| {
            let p = eval_vec3(&cam.position, f, fps);
            let t = eval_vec3(&cam.target, f, fps);
            orbit_camera_point(p, t, yaw, pitch, zoom)
        })
        .collect();
    let orig_pos = cam.position.clone();
    for i in 0..3 {
        let was_const = matches!(orig_pos[i], AnimValue::Constant(_));
        let all_equal = samples.iter().all(|s| (s[i] - samples[0][i]).abs() < 1e-6);
        if was_const && all_equal {
            cam.position[i] = AnimValue::Constant(samples[0][i]);
        } else {
            let keyframes: Vec<Keyframe> = frames
                .iter()
                .zip(samples.iter())
                .map(|(&f, s)| Keyframe {
                    frame: f,
                    value: s[i],
                    easing: keyframe_easing_at(&orig_pos[i], f),
                })
                .collect();
            cam.position[i] = AnimValue::Keyframes { keyframes };
        }
    }
}

fn match_scene_voice_track<'a>(
    tracks: &'a [VoiceTrackSpec],
    scene_idx: usize,
    scene_count: usize,
    scene_id: &str,
    start_sec: f64,
    end_sec: f64,
) -> Option<&'a VoiceTrackSpec> {
    if tracks.is_empty() {
        return None;
    }
    // 1. Filename stem match against scene id
    if let Some(vt) = tracks.iter().find(|vt| {
        Path::new(&vt.wav)
            .file_stem()
            .and_then(|s| s.to_str())
            .is_some_and(|stem| stem.eq_ignore_ascii_case(scene_id))
    }) {
        return Some(vt);
    }
    // 2. Start time overlapping scene window (preferring closest to scene start_sec)
    let mut in_window: Vec<&VoiceTrackSpec> = tracks
        .iter()
        .filter(|vt| vt.start_sec >= start_sec - 0.25 && vt.start_sec < end_sec - 0.05)
        .collect();
    if !in_window.is_empty() {
        in_window.sort_by(|a, b| {
            (a.start_sec - start_sec)
                .abs()
                .total_cmp(&(b.start_sec - start_sec).abs())
        });
        return Some(in_window[0]);
    }
    // 3. 1-to-1 positional fallback when voice track count matches scene count
    if tracks.len() == scene_count {
        return tracks.get(scene_idx);
    }
    None
}

/// Apply storyboard `DirectionOverrides` cleanly onto a `FilmIr` (reordering, dropping cut scenes if requested,
/// updating timing/transitions/notes/optics) without losing animations or unedited fields.
pub fn apply_direction_to_film(
    film: &FilmIr,
    dir: &DirectionOverrides,
    drop_cut: bool,
) -> FilmIr {
    let mut out = film.clone();
    let ov_map: HashMap<&str, &SceneDirectionOverride> =
        dir.scenes.iter().map(|s| (s.id.as_str(), s)).collect();

    // Optional scene reorder (deterministic original Vec order for any scenes omitted from scene_order)
    if !dir.scene_order.is_empty() {
        let orig = std::mem::take(&mut out.scenes);
        let mut by_id: HashMap<String, FilmSceneEntry> = orig
            .iter()
            .map(|e| (e.id.clone(), e.clone()))
            .collect();
        let mut reordered = Vec::with_capacity(orig.len());
        for id in &dir.scene_order {
            if let Some(entry) = by_id.remove(id) {
                reordered.push(entry);
            }
        }
        for orig_entry in orig {
            if let Some(entry) = by_id.remove(&orig_entry.id) {
                reordered.push(entry);
            }
        }
        out.scenes = reordered;
    }

    let orig_scenes = std::mem::take(&mut out.scenes);
    let mut final_scenes = Vec::with_capacity(orig_scenes.len());
    for mut entry in orig_scenes {
        if let Some(ov) = ov_map.get(entry.id.as_str()) {
            if drop_cut && ov.status.as_deref() == Some("cut") {
                continue;
            }
            if let Some(dur) = ov.duration_frames
                && dur >= 1
            {
                entry.scene.canvas.duration_frames = dur;
            }
            if let Some(tr) = ov.transition {
                entry.transition = tr;
            }
            if let Some(ovl) = ov.overlap_prev_frames {
                entry.overlap_prev_frames = ovl;
            }

            let meta = entry.scene.meta.get_or_insert_with(SceneMeta::default);
            if let Some(st) = &ov.status {
                meta.status = st.clone();
            }
            if let Some(notes) = &ov.director_notes {
                meta.director_notes = notes.clone();
            }
            if let Some(narr) = &ov.narration {
                meta.narration = narr.clone();
            }

            // Apply editable 2D overlay typography overrides (`kicker`, `headline`, `subline`)
            apply_scene_overlay_text(&mut entry.scene.nodes, &ov.kicker, &ov.headline, &ov.subline);

            if let Some(ref mut cin) = entry.scene.cinema {
                if let Some(v) = ov.fov_deg
                    && v.is_finite()
                {
                    cin.camera.fov_deg = AnimValue::Constant(v.clamp(10.0, 130.0));
                }
                if let Some(v) = ov.focus_distance
                    && v.is_finite()
                {
                    cin.camera.focus_distance = AnimValue::Constant(v.clamp(0.15, 200.0));
                }
                if let Some(v) = ov.aperture
                    && v.is_finite()
                {
                    cin.camera.aperture = AnimValue::Constant(v.clamp(0.0, 1.0));
                }
                if ov.cam_yaw_offset_deg.is_some()
                    || ov.cam_pitch_offset_deg.is_some()
                    || ov.cam_zoom_mul.is_some()
                {
                    apply_camera_orbit_offset(
                        &mut cin.camera,
                        ov.cam_yaw_offset_deg.unwrap_or(0.0),
                        ov.cam_pitch_offset_deg.unwrap_or(0.0),
                        ov.cam_zoom_mul.unwrap_or(1.0),
                        entry.scene.canvas.duration_frames,
                        entry.scene.canvas.fps.max(1) as f64,
                    );
                }
                if let Some(v) = ov.warmth
                    && v.is_finite()
                {
                    cin.post_fx.warmth = AnimValue::Constant(v.clamp(-1.0, 1.0));
                }
                if let Some(v) = ov.film_grain
                    && v.is_finite()
                {
                    cin.post_fx.film_grain = AnimValue::Constant(v.clamp(0.0, 0.3));
                }
                if let Some(v) = ov.vignette
                    && v.is_finite()
                {
                    cin.post_fx.vignette = AnimValue::Constant(v.clamp(0.0, 1.0));
                }
                if let Some(v) = ov.bloom_intensity
                    && v.is_finite()
                {
                    cin.post_fx.bloom_intensity = AnimValue::Constant(v.clamp(0.0, 4.0));
                }
            }

            // Apply Cinema Grade / Look / Vizvim Film overrides (works on BOTH 2D and 3D scenes!)
            let has_grade_ov = ov.look.is_some()
                || ov.film_stock.is_some()
                || ov.film_gauge.is_some()
                || ov.halation.is_some()
                || ov.grade_grain.is_some()
                || ov.lut_path.is_some()
                || ov.aspect_matte.is_some();
            if has_grade_ov {
                let g = entry.scene.grade.get_or_insert_with(CinemaGradeConfig::default);
                if let Some(ref lk) = ov.look {
                    if lk.trim().is_empty() || lk.eq_ignore_ascii_case("none") {
                        g.look = None;
                    } else {
                        g.look = Some(lk.clone());
                    }
                }
                if let Some(st) = ov.film_stock {
                    g.film_stock = Some(st);
                }
                if let Some(gg) = ov.film_gauge {
                    g.film_gauge = Some(gg);
                }
                if let Some(h) = ov.halation
                    && h.is_finite()
                {
                    g.halation = Some(h.clamp(0.0, 2.5));
                }
                if let Some(gr) = ov.grade_grain
                    && gr.is_finite()
                {
                    g.grain = Some(gr.clamp(0.0, 2.5));
                }
                if let Some(ref lp) = ov.lut_path {
                    g.lut_path = if lp.trim().is_empty() {
                        None
                    } else {
                        Some(lp.trim().to_string())
                    };
                }
                if let Some(am) = ov.aspect_matte {
                    g.aspect_matte = Some(am);
                }
            }

            // Apply Cinema Audio Transition DSP overrides
            let has_atr_ov = ov.j_cut_sec.is_some()
                || ov.l_cut_sec.is_some()
                || ov.filter_sweep.is_some()
                || ov.reverse_reverb.is_some()
                || ov.tape_stop.is_some()
                || ov.auto_sfx.is_some();
            if has_atr_ov {
                let atr = entry
                    .audio_transition
                    .get_or_insert_with(AudioTransitionSpec::default);
                if let Some(v) = ov.j_cut_sec
                    && v.is_finite()
                {
                    atr.j_cut_sec = v.clamp(0.0, 4.0);
                }
                if let Some(v) = ov.l_cut_sec
                    && v.is_finite()
                {
                    atr.l_cut_sec = v.clamp(0.0, 4.0);
                }
                if let Some(sw) = ov.filter_sweep {
                    atr.filter_sweep = sw;
                }
                if let Some(rv) = ov.reverse_reverb {
                    atr.reverse_reverb = rv;
                }
                if let Some(ts) = ov.tape_stop {
                    atr.tape_stop = ts;
                }
                if let Some(asfx) = ov.auto_sfx {
                    atr.auto_sfx = Some(asfx);
                }
            }
        }
        final_scenes.push(entry);
    }

    if !final_scenes.is_empty() {
        out.scenes = final_scenes;
    } else {
        out.scenes = film.scenes.clone();
    }
    out
}

fn select_scene_keyframes(entry: &FilmSceneEntry, count: usize) -> Vec<(String, u32)> {
    let dur = entry.scene.canvas.duration_frames.max(1);
    if let Some(meta) = &entry.scene.meta
        && !meta.preview_frames.is_empty()
    {
        let labels = ["Entry", "Hero", "Exit"];
        return meta
            .preview_frames
            .iter()
            .enumerate()
            .map(|(i, &f)| {
                let lbl = labels.get(i).copied().unwrap_or("Beat").to_string();
                (lbl, f.min(dur - 1))
            })
            .collect();
    }

    let last = dur - 1;
    match count {
        1 => vec![("Hero".to_string(), (((dur as f64) * 0.50).round() as u32).min(last))],
        2 => vec![
            ("Entry".to_string(), (((dur as f64) * 0.18).round() as u32).min(last)),
            ("Hero".to_string(), (((dur as f64) * 0.72).round() as u32).min(last)),
        ],
        _ => vec![
            ("Entry".to_string(), (((dur as f64) * 0.15).round() as u32).min(last)),
            ("Hero".to_string(), (((dur as f64) * 0.50).round() as u32).min(last)),
            ("Exit".to_string(), (((dur as f64) * 0.85).round() as u32).min(last)),
        ],
    }
}

fn encode_rgba_png_bytes(width: u32, height: u32, rgba: &[u8]) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    {
        let mut enc = png::Encoder::new(&mut out, width, height);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut writer = enc.write_header().context("PNG header write failed")?;
        writer.write_image_data(rgba).context("PNG encode failed")?;
    }
    Ok(out)
}

/// Generate a fast GPU-rendered visual storyboard (PNG keyframes + contact sheet + `storyboard.json` + interactive `index.html`).
pub fn generate_storyboard(
    film: &FilmIr,
    assets: &mut AssetLibrary,
    cfg: &StoryboardConfig,
) -> Result<StoryboardReport> {
    let t0 = Instant::now();
    let compiled = CompiledFilmTimeline::compile(film)?;
    let width = compiled.width;
    let height = compiled.height;
    let fps = compiled.fps;

    let preview_w = cfg.preview_width.clamp(160, width).max(160);
    let preview_h = (((preview_w as f64) * (height as f64) / (width.max(1) as f64)).round() as u32)
        .max(120);

    std::fs::create_dir_all(&cfg.out_dir)
        .with_context(|| format!("Failed creating storyboard dir {}", cfg.out_dir.display()))?;
    let frames_dir = cfg.out_dir.join("frames");
    std::fs::create_dir_all(&frames_dir)?;

    let mut gpu = HeadlessGpu::new(width, height, cfg.aa_config)?;
    let mut merged_fonts = HashMap::new();
    for entry in &film.scenes {
        for (k, v) in &entry.scene.fonts {
            merged_fonts.insert(k.clone(), v.clone());
        }
    }
    let mut fonts = FontLibrary::new(merged_fonts);
    let mut backdrop_cache = StaticBackdropCache::new();
    let mut vello_scene = Scene::new();
    let mut rgba_full = vec![0u8; (width as usize) * (height as usize) * 4];

    let mut manifest_scenes: Vec<StoryboardSceneEntry> = Vec::with_capacity(film.scenes.len());
    let mut contact_tiles: Vec<(u32, u32, Vec<u8>)> = Vec::new();
    let mut total_kf = 0usize;

    for (idx, (entry, span)) in film.scenes.iter().zip(compiled.spans.iter()).enumerate() {
        let picks = select_scene_keyframes(entry, cfg.frames_per_scene.clamp(1, 3));
        let mut frame_previews = Vec::with_capacity(picks.len());

        for (label, local_f) in picks {
            vello_scene.reset();
            let base_color = append_frame_scene_with_assets(
                &entry.scene,
                &mut fonts,
                Some(assets),
                local_f,
                &mut vello_scene,
                Some(&entry.id),
                Some(&mut backdrop_cache),
                1.0,
                None,
            )?;

            let merged_grade = match (&film.grade, &entry.scene.grade) {
                (Some(fg), Some(sg)) => Some(fg.merged_with(sg)),
                (Some(fg), None) => Some(fg.clone()),
                (None, Some(sg)) => Some(sg.clone()),
                (None, None) => None,
            };
            let grade_active = merged_grade.as_ref().is_some_and(|g| g.is_active());
            if entry.scene.cinema.is_some() || entry.scene.shader.is_some() || grade_active {
                let sub = CinemaSliceSubmission {
                    vello_scene: &vello_scene,
                    base_color,
                    cinema: entry.scene.cinema.as_ref(),
                    shader: entry.scene.shader.as_ref(),
                    grade: merged_grade.as_ref(),
                    local_frame: local_f,
                    fps: fps as f64,
                    slice_alpha: 1.0,
                    clip_x_norm: None,
                    transition: TransitionKind::Cut,
                    transition_progress: 0.0,
                };
                gpu.submit_cinema_slices(0, &[sub], assets)?;
            } else {
                gpu.submit_frame(0, &vello_scene, base_color)?;
            }
            gpu.readback_frame(0, &mut rgba_full)?;

            // Downscale cleanly to preview dimensions for lightweight PNG + embedded HTML preview
            let full_img: ImageBuffer<Rgba<u8>, _> =
                ImageBuffer::from_raw(width, height, rgba_full.clone())
                    .context("Failed wrapping GPU framebuffer")?;
            let resized = imageops::resize(
                &full_img,
                preview_w,
                preview_h,
                imageops::FilterType::Triangle,
            );
            let small_rgba = resized.into_raw();

            let file_name = format!(
                "s{:02}_{}_{}_f{:03}.png",
                idx + 1,
                entry.id.replace(|c: char| !c.is_ascii_alphanumeric() && c != '_', "_"),
                label.to_ascii_lowercase(),
                local_f
            );
            let rel_path = format!("frames/{file_name}");
            let abs_path = frames_dir.join(&file_name);
            let png_bytes = encode_rgba_png_bytes(preview_w, preview_h, &small_rgba)?;
            std::fs::write(&abs_path, &png_bytes)?;

            let data_uri = format!(
                "data:image/png;base64,{}",
                base64::engine::general_purpose::STANDARD.encode(&png_bytes)
            );
            if label == "Hero" || frame_previews.is_empty() {
                // Keep Hero tile for contact sheet (replace Entry if Hero arrives)
                if label == "Hero" && contact_tiles.len() == idx + 1 {
                    contact_tiles[idx] = (preview_w, preview_h, small_rgba);
                } else if contact_tiles.len() == idx {
                    contact_tiles.push((preview_w, preview_h, small_rgba));
                }
            }

            frame_previews.push(StoryboardFramePreview {
                label,
                local_frame: local_f,
                global_frame: span.start_frame + local_f,
                png_file: rel_path,
                data_uri,
            });
            total_kf += 1;
        }

        let start_sec = (span.start_frame as f64) / (fps as f64);
        let dur_sec = (span.duration_frames as f64) / (fps as f64);
        let end_sec = start_sec + dur_sec;

        // Collect audio SFX cues overlapping this scene & matching voice track
        let mut sfx_cues = Vec::new();
        let mut voice_wav: Option<String> = None;
        let mut voice_start_sec: Option<f64> = None;
        if let Some(amap) = &film.audio_map {
            for ev in &amap.sfx {
                if ev.time_sec >= start_sec - 0.05 && ev.time_sec < end_sec {
                    sfx_cues.push(StoryboardSfxCue {
                        time_sec: ev.time_sec,
                        kind: sfx_kind_label(&ev.kind),
                        gain: ev.gain,
                        pan: ev.pan,
                    });
                }
            }
            if let Some(vt) = match_scene_voice_track(
                &amap.voice_tracks,
                idx,
                film.scenes.len(),
                &entry.id,
                start_sec,
                end_sec,
            ) {
                voice_wav = Some(vt.wav.clone());
                voice_start_sec = Some(vt.start_sec);
            }
        }
        let (kicker, headline, subline) = extract_scene_overlay_text(&entry.scene.nodes);

        let mid_f = (span.duration_frames as f64) * 0.5;
        let (has_cinema, fov, focus, ap, warmth, grain, vig, bloom) =
            if let Some(c) = &entry.scene.cinema {
                (
                    true,
                    Some((eval_anim(&c.camera.fov_deg, mid_f, fps as f64) * 10.0).round() / 10.0),
                    Some((eval_anim(&c.camera.focus_distance, mid_f, fps as f64) * 100.0).round() / 100.0),
                    Some((eval_anim(&c.camera.aperture, mid_f, fps as f64) * 100.0).round() / 100.0),
                    Some((eval_anim(&c.post_fx.warmth, mid_f, fps as f64) * 100.0).round() / 100.0),
                    Some((eval_anim(&c.post_fx.film_grain, mid_f, fps as f64) * 1000.0).round() / 1000.0),
                    Some((eval_anim(&c.post_fx.vignette, mid_f, fps as f64) * 100.0).round() / 100.0),
                    Some((eval_anim(&c.post_fx.bloom_intensity, mid_f, fps as f64) * 100.0).round() / 100.0),
                )
            } else {
                (false, None, None, None, None, None, None, None)
            };

        let merged_scene_grade = match (&film.grade, &entry.scene.grade) {
            (Some(fg), Some(sg)) => Some(fg.merged_with(sg)),
            (Some(fg), None) => Some(fg.clone()),
            (None, Some(sg)) => Some(sg.clone()),
            (None, None) => None,
        };
        let resolved_grade_opt = merged_scene_grade
            .as_ref()
            .and_then(|g| resolve_grade(g).ok());

        let meta = entry.scene.meta.clone().unwrap_or_default();
        manifest_scenes.push(StoryboardSceneEntry {
            index: idx,
            id: entry.id.clone(),
            title: if meta.title.is_empty() {
                entry.id.clone()
            } else {
                meta.title
            },
            beat: meta.beat,
            speaker: meta.speaker,
            narration: meta.narration,
            camera_notes: meta.camera_notes,
            director_notes: meta.director_notes,
            status: if meta.status.is_empty() {
                "draft".to_string()
            } else {
                meta.status
            },
            start_frame: span.start_frame,
            end_frame: span.end_frame,
            duration_frames: span.duration_frames,
            start_sec,
            duration_sec: dur_sec,
            overlap_prev_frames: span.overlap_prev_frames,
            transition: span.transition,
            has_cinema,
            camera_fov: fov,
            focus_distance: focus,
            aperture: ap,
            warmth,
            film_grain: grain,
            vignette: vig,
            bloom_intensity: bloom,
            look: resolved_grade_opt.as_ref().and_then(|r| r.look_id.clone()),
            film_stock: resolved_grade_opt.as_ref().map(|r| r.film_stock),
            film_gauge: resolved_grade_opt.as_ref().map(|r| r.film_gauge),
            halation: resolved_grade_opt.as_ref().map(|r| r.halation),
            grade_grain: resolved_grade_opt.as_ref().map(|r| r.grain),
            lut_path: resolved_grade_opt.as_ref().and_then(|r| r.lut_path.clone()),
            aspect_matte: resolved_grade_opt.as_ref().map(|r| r.aspect_matte),
            audio_transition: entry.audio_transition.clone(),
            voice_wav,
            voice_start_sec,
            kicker,
            headline,
            subline,
            sfx_cues,
            sources: meta.sources,
            frames: frame_previews,
        });
    }

    // Build stitched contact sheet PNG (clean grid with dark gallery gutters)
    let sheet_path = cfg
        .sheet_path
        .clone()
        .unwrap_or_else(|| cfg.out_dir.join("storyboard_sheet.png"));
    if !contact_tiles.is_empty() {
        let cols = if height > width {
            contact_tiles.len().min(5) as u32
        } else {
            contact_tiles.len().min(3) as u32
        };
        let rows = (contact_tiles.len() as u32).div_ceil(cols);
        let pad = 16u32;
        let sheet_w = cols * preview_w + (cols + 1) * pad;
        let sheet_h = rows * preview_h + (rows + 1) * pad;
        let mut sheet = vec![24u8; (sheet_w as usize) * (sheet_h as usize) * 4];
        for px in sheet.chunks_exact_mut(4) {
            px[0] = 22;
            px[1] = 22;
            px[2] = 24;
            px[3] = 255;
        }
        for (i, (tw, th, pixels)) in contact_tiles.iter().enumerate() {
            let c = (i as u32) % cols;
            let r = (i as u32) / cols;
            let ox = pad + c * (*tw + pad);
            let oy = pad + r * (*th + pad);
            for y in 0..*th {
                let src_row = (y * *tw * 4) as usize;
                let dst_row = (((oy + y) * sheet_w + ox) * 4) as usize;
                let row_len = (*tw * 4) as usize;
                sheet[dst_row..dst_row + row_len]
                    .copy_from_slice(&pixels[src_row..src_row + row_len]);
            }
        }
        write_png_rgba(&sheet_path, sheet_w, sheet_h, &sheet)?;
    }

    let elapsed_ms = t0.elapsed().as_millis() as u64;
    let catalog = build_engine_catalog();
    let available_looks: Vec<StoryboardCatalogOption> = catalog
        .looks
        .iter()
        .map(|l| StoryboardCatalogOption {
            id: l.id.to_string(),
            name: l.name.to_string(),
            category: l.category.to_string(),
            summary: l.summary.to_string(),
            default_overlap_frames: None,
            auto_sfx: None,
        })
        .collect();
    let available_transitions: Vec<StoryboardCatalogOption> = catalog
        .transitions
        .iter()
        .map(|t| StoryboardCatalogOption {
            id: t.id.to_string(),
            name: t.name.to_string(),
            category: t.category.to_string(),
            summary: t.summary.to_string(),
            default_overlap_frames: t.default_overlap_frames,
            auto_sfx: t.auto_sfx.map(|s| s.to_string()),
        })
        .collect();
    let manifest = StoryboardManifest {
        version: 1,
        title: cfg.title.clone(),
        width,
        height,
        preview_width: preview_w,
        preview_height: preview_h,
        fps,
        total_frames: compiled.total_frames,
        total_duration_sec: compiled.total_duration_sec(),
        preview_render_ms: elapsed_ms,
        film_look: film.grade.as_ref().and_then(|g| g.look.clone()),
        available_looks,
        available_transitions,
        scenes: manifest_scenes,
    };

    let manifest_path = cfg.out_dir.join("storyboard.json");
    let manifest_json = serde_json::to_string_pretty(&manifest)?;
    std::fs::write(&manifest_path, &manifest_json)?;

    // Escape `</`, `<!--`, and JS line separators so inline script embedding is XSS-safe
    let safe_inline_json = serde_json::to_string(&manifest)?
        .replace("</", "<\\/")
        .replace("<!--", "<\\!--")
        .replace('\u{2028}', "\\u2028")
        .replace('\u{2029}', "\\u2029");
    let html = STORYBOARD_HTML_TEMPLATE.replace("__STORYBOARD_JSON_PAYLOAD__", &safe_inline_json);
    let html_path = cfg
        .html_path
        .clone()
        .unwrap_or_else(|| cfg.out_dir.join("index.html"));
    if let Some(parent) = html_path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent)?;
    }
    std::fs::write(&html_path, html)?;

    Ok(StoryboardReport {
        manifest_path,
        html_path,
        sheet_path,
        scenes_count: manifest.scenes.len(),
        keyframes_rendered: total_kf,
        elapsed_ms,
    })
}

/// Convenience helper: wrap a single `SceneIr` into a 1-scene `FilmIr` so `storyboard` works on both.
pub fn wrap_scene_as_film(scene: &crate::ir::SceneIr) -> FilmIr {
    FilmIr {
        version: 1,
        width: scene.canvas.width,
        height: scene.canvas.height,
        fps: scene.canvas.fps,
        audio_path: None,
        audio_map: None,
        grade: None,
        scenes: vec![FilmSceneEntry {
            id: scene
                .meta
                .as_ref()
                .and_then(|m| if m.title.is_empty() { None } else { Some(m.title.clone()) })
                .unwrap_or_else(|| "scene_01".to_string()),
            scene: scene.clone(),
            overlap_prev_frames: 0,
            transition: TransitionKind::Cut,
            audio_transition: None,
        }],
    }
}

/// Load a `DirectionOverrides` JSON file from disk.
pub fn load_direction_overrides(path: &Path) -> Result<DirectionOverrides> {
    let raw = std::fs::read_to_string(path)
        .with_context(|| format!("Failed reading direction JSON {}", path.display()))?;
    let ov: DirectionOverrides = serde_json::from_str(&raw)
        .with_context(|| format!("Failed parsing direction JSON {}", path.display()))?;
    if ov.scenes.is_empty() && ov.scene_order.is_empty() {
        bail!("Direction JSON `{}` contains no scene overrides or ordering", path.display());
    }
    Ok(ov)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::cinema3d::CinemaConfig;
    use crate::ir::{CanvasConfig, ColorTrack, SceneIr};

    #[test]
    fn apply_direction_reorders_drops_cut_and_updates_optics() {
        let mk_scene = |id: &str, dur: u32| FilmSceneEntry {
            id: id.to_string(),
            overlap_prev_frames: 0,
            transition: TransitionKind::Cut,
            audio_transition: None,
            scene: SceneIr {
                version: 1,
                canvas: CanvasConfig {
                    width: 1080,
                    height: 1920,
                    fps: 30,
                    duration_frames: dur,
                    bg_color: ColorTrack::Static("#0A0A0C".to_string()),
                },
                fonts: HashMap::new(),
                meta: Some(SceneMeta {
                    title: id.to_string(),
                    ..SceneMeta::default()
                }),
                cinema: Some(CinemaConfig::default()),
                shader: None,
                grade: None,
                backdrops: Vec::new(),
                nodes: Vec::new(),
            },
        };
        let film = FilmIr {
            version: 1,
            width: 1080,
            height: 1920,
            fps: 30,
            audio_path: None,
            audio_map: None,
            grade: None,
            scenes: vec![mk_scene("s1", 60), mk_scene("s2", 90), mk_scene("s3", 75)],
        };
        let dir = DirectionOverrides {
            version: 1,
            film_title: Some("Directed Cut".to_string()),
            scene_order: vec!["s3".to_string(), "s1".to_string(), "s2".to_string()],
            scenes: vec![
                SceneDirectionOverride {
                    id: "s1".to_string(),
                    status: Some("approved".to_string()),
                    director_notes: Some("Tighter rack focus".to_string()),
                    duration_frames: Some(72),
                    transition: Some(TransitionKind::Crossfade),
                    fov_deg: Some(36.0),
                    focus_distance: Some(3.2),
                    aperture: Some(0.65),
                    ..SceneDirectionOverride::default()
                },
                SceneDirectionOverride {
                    id: "s2".to_string(),
                    status: Some("cut".to_string()),
                    ..SceneDirectionOverride::default()
                },
            ],
        };

        let updated = apply_direction_to_film(&film, &dir, true);
        assert_eq!(updated.scenes.len(), 2);
        assert_eq!(updated.scenes[0].id, "s3");
        assert_eq!(updated.scenes[1].id, "s1");
        assert_eq!(updated.scenes[1].scene.canvas.duration_frames, 72);
        assert_eq!(updated.scenes[1].transition, TransitionKind::Crossfade);
        assert_eq!(
            updated.scenes[1].scene.meta.as_ref().unwrap().director_notes,
            "Tighter rack focus"
        );
        let cin = updated.scenes[1].scene.cinema.as_ref().unwrap();
        assert_eq!(eval_anim(&cin.camera.fov_deg, 0.0, 30.0), 36.0);
        assert_eq!(eval_anim(&cin.camera.focus_distance, 0.0, 30.0), 3.2);
        assert_eq!(eval_anim(&cin.camera.aperture, 0.0, 30.0), 0.65);
    }

    #[test]
    fn extract_and_apply_overlay_text_overrides() {
        let mk_text = |s: &str| Node {
            id: None,
            style: Default::default(),
            transform: Default::default(),
            opacity: AnimValue::Constant(1.0),
            visible_range: None,
            clip_overflow: false,
            kind: NodeKind::Text {
                text: s.to_string(),
                counter: None,
                font_family: "sans".to_string(),
                font_weight: Default::default(),
                italic: false,
                font_size: 32.0,
                line_height: None,
                letter_spacing: 0.0,
                color: ColorTrack::Static("#FFFFFF".to_string()),
                align: Default::default(),
                reveal: None,
            },
        };
        let nested_root = Node {
            id: None,
            style: Default::default(),
            transform: Default::default(),
            opacity: AnimValue::Constant(1.0),
            visible_range: None,
            clip_overflow: false,
            kind: NodeKind::FlexBox {
                fill: None,
                gradient: None,
                stroke: None,
                stroke_width: 0.0,
                border_radius: 0.0,
                shadow: None,
                children: vec![
                    mk_text("1963 · MODENA"),
                    mk_text("ORIGINAL HEADLINE"),
                    Node {
                        id: None,
                        style: Default::default(),
                        transform: Default::default(),
                        opacity: AnimValue::Constant(1.0),
                        visible_range: None,
                        clip_overflow: false,
                        kind: NodeKind::Rect {
                            fill: None,
                            gradient: None,
                            stroke: None,
                            stroke_width: 0.0,
                            border_radius: 0.0,
                            dash_array: Vec::new(),
                            shadow: None,
                            children: vec![mk_text("ORIGINAL SUBLINE")],
                        },
                    },
                ],
            },
        };

        let (k, h, s) = extract_scene_overlay_text(std::slice::from_ref(&nested_root));
        assert_eq!(k.as_deref(), Some("1963 · MODENA"));
        assert_eq!(h.as_deref(), Some("ORIGINAL HEADLINE"));
        assert_eq!(s.as_deref(), Some("ORIGINAL SUBLINE"));

        let film = FilmIr {
            version: 1,
            width: 1080,
            height: 1920,
            fps: 30,
            audio_path: None,
            audio_map: None,
            grade: None,
            scenes: vec![FilmSceneEntry {
                id: "s01".to_string(),
                overlap_prev_frames: 0,
                transition: TransitionKind::Cut,
                audio_transition: None,
                scene: SceneIr {
                    version: 1,
                    canvas: CanvasConfig {
                        width: 1080,
                        height: 1920,
                        fps: 30,
                        duration_frames: 60,
                        bg_color: ColorTrack::Static("#000000".to_string()),
                    },
                    fonts: HashMap::new(),
                    meta: None,
                    cinema: None,
                    shader: None,
                    grade: None,
                    backdrops: Vec::new(),
                    nodes: vec![nested_root],
                },
            }],
        };

        let dir = DirectionOverrides {
            version: 1,
            film_title: None,
            scene_order: Vec::new(),
            scenes: vec![SceneDirectionOverride {
                id: "s01".to_string(),
                kicker: Some("1963 · SANT'AGATA".to_string()),
                headline: Some("   ".to_string()), // blank should preserve original
                subline: Some("UPDATED LOWER THIRD".to_string()),
                ..SceneDirectionOverride::default()
            }],
        };
        let updated = apply_direction_to_film(&film, &dir, false);
        let (uk, uh, us) = extract_scene_overlay_text(&updated.scenes[0].scene.nodes);
        assert_eq!(uk.as_deref(), Some("1963 · SANT'AGATA"));
        assert_eq!(uh.as_deref(), Some("ORIGINAL HEADLINE"));
        assert_eq!(us.as_deref(), Some("UPDATED LOWER THIRD"));
    }

    #[test]
    fn apply_direction_camera_orbit_preserves_keyframes_and_spherical_math() {
        // 1. Exact constant spherical orbit checks
        let p_yaw = orbit_camera_point([0.0, 0.0, 5.0], [0.0, 0.0, 0.0], 90.0, 0.0, 1.0);
        assert!((p_yaw[0] - 5.0).abs() < 1e-6);
        assert!(p_yaw[1].abs() < 1e-6);
        assert!(p_yaw[2].abs() < 1e-6);

        let p_pitch = orbit_camera_point([0.0, 0.0, 5.0], [0.0, 0.0, 0.0], 0.0, 30.0, 1.0);
        assert!(p_pitch[0].abs() < 1e-6);
        assert!((p_pitch[1] - 2.5).abs() < 1e-6);
        assert!((p_pitch[2] - 5.0 * 30.0_f64.to_radians().cos()).abs() < 1e-6);

        let p_zoom = orbit_camera_point([0.0, 0.0, 5.0], [0.0, 0.0, 0.0], 0.0, 0.0, 2.0);
        assert!((p_zoom[2] - 2.5).abs() < 1e-6);

        // 2. Keyframe animation preservation under orbit + pitch + zoom around moving target
        let mut cin = CinemaConfig::default();
        cin.camera.position = [
            AnimValue::Keyframes {
                keyframes: vec![
                    Keyframe { frame: 0.0, value: 0.0, easing: Easing::EaseInOutCubic },
                    Keyframe { frame: 60.0, value: 2.0, easing: Easing::EaseInOutCubic },
                ],
            },
            AnimValue::Constant(1.0),
            AnimValue::Keyframes {
                keyframes: vec![
                    Keyframe { frame: 0.0, value: 4.0, easing: Easing::EaseInOutCubic },
                    Keyframe { frame: 60.0, value: 4.0, easing: Easing::EaseInOutCubic },
                ],
            },
        ];
        cin.camera.target = [
            AnimValue::Constant(0.0),
            AnimValue::Constant(1.0),
            AnimValue::Constant(0.0),
        ];

        let film = FilmIr {
            version: 1,
            width: 1080,
            height: 1920,
            fps: 30,
            audio_path: None,
            audio_map: None,
            grade: None,
            scenes: vec![FilmSceneEntry {
                id: "s_cam".to_string(),
                overlap_prev_frames: 0,
                transition: TransitionKind::Cut,
                audio_transition: None,
                scene: SceneIr {
                    version: 1,
                    canvas: CanvasConfig {
                        width: 1080,
                        height: 1920,
                        fps: 30,
                        duration_frames: 60,
                        bg_color: ColorTrack::Static("#000000".to_string()),
                    },
                    fonts: HashMap::new(),
                    meta: None,
                    cinema: Some(cin),
                    shader: None,
                    grade: None,
                    backdrops: Vec::new(),
                    nodes: Vec::new(),
                },
            }],
        };

        let dir = DirectionOverrides {
            version: 1,
            film_title: None,
            scene_order: Vec::new(),
            scenes: vec![SceneDirectionOverride {
                id: "s_cam".to_string(),
                cam_yaw_offset_deg: Some(45.0),
                cam_pitch_offset_deg: Some(15.0),
                cam_zoom_mul: Some(1.25),
                ..SceneDirectionOverride::default()
            }],
        };
        let updated = apply_direction_to_film(&film, &dir, false);
        let ucam = &updated.scenes[0].scene.cinema.as_ref().unwrap().camera;

        // X and Z must remain Keyframes with preserved EaseInOutCubic easing
        match &ucam.position[0] {
            AnimValue::Keyframes { keyframes } => {
                assert_eq!(keyframes.len(), 2);
                assert_eq!(keyframes[0].frame, 0.0);
                assert_eq!(keyframes[1].frame, 60.0);
                assert_eq!(keyframes[0].easing, Easing::EaseInOutCubic);
            }
            other => panic!("Expected Keyframes on X, got {other:?}"),
        }

        // Verify frame 0 radius shrunk by 1.25x and elevated by +15 deg around target (0, 1, 0)
        let f0 = eval_vec3(&ucam.position, 0.0, 30.0);
        let r0 = ((f0[0]).powi(2) + (f0[1] - 1.0).powi(2) + (f0[2]).powi(2)).sqrt();
        assert!((r0 - (4.0 / 1.25)).abs() < 1e-5, "r0={r0}");
        assert!(f0[1] > 1.0 + 0.5, "expected elevated Y, got {}", f0[1]);

        // Verify frame 60 also remained animated (distinct from frame 0) and scaled by 1.25x
        let f60 = eval_vec3(&ucam.position, 60.0, 30.0);
        let orig_r60 = (2.0_f64.powi(2) + 4.0_f64.powi(2)).sqrt();
        let r60 = ((f60[0]).powi(2) + (f60[1] - 1.0).powi(2) + (f60[2]).powi(2)).sqrt();
        assert!((r60 - (orig_r60 / 1.25)).abs() < 1e-5, "r60={r60}");
        assert!((f60[0] - f0[0]).abs() > 0.2 || (f60[2] - f0[2]).abs() > 0.2);
    }

    #[test]
    fn match_voice_track_matches_stem_window_and_index() {
        let tracks = vec![
            VoiceTrackSpec {
                wav: "/tmp/voice/clips/s01_intro.wav".to_string(),
                start_sec: 0.15,
                gain: 1.0,
                pan: 0.0,
                speaker: Some("narrator".to_string()),
                profile: Default::default(),
                fade_in_sec: 0.0,
                fade_out_sec: 0.0,
                fade_curve: Default::default(),
            },
            VoiceTrackSpec {
                wav: "/tmp/voice/clips/custom_clip.wav".to_string(),
                start_sec: 5.2,
                gain: 1.0,
                pan: 0.0,
                speaker: Some("narrator".to_string()),
                profile: Default::default(),
                fade_in_sec: 0.0,
                fade_out_sec: 0.0,
                fade_curve: Default::default(),
            },
        ];
        let m0 = match_scene_voice_track(&tracks, 0, 2, "s01_intro", 0.0, 5.0).unwrap();
        assert!(m0.wav.ends_with("s01_intro.wav"));
        let m1 = match_scene_voice_track(&tracks, 1, 2, "s02_body", 5.0, 10.0).unwrap();
        assert!(m1.wav.ends_with("custom_clip.wav"));
    }
}
