//! Visual Storyboard Generator & Early Direction Override Engine.
//!
//! Renders representative key frames (Entry / Hero / Exit) per scene using the exact
//! headless Vulkan GPU pipeline in milliseconds, stitches a labeled contact sheet PNG,
//! outputs a structured `storyboard.json` manifest, and embeds everything into a
//! self-contained Notion-calm interactive Visual Storyboard & Direction Studio HTML app.

use crate::anim::eval_anim;
use crate::assets::AssetLibrary;
use crate::audio::{AudioTransitionSpec, FilterSweepKind, SfxKind};
use crate::catalog::build_engine_catalog;
use crate::fonts::FontLibrary;
use crate::gpu::{CinemaSliceSubmission, HeadlessGpu};
use crate::grade::{AspectMatte, CinemaGradeConfig, FilmGauge, FilmStock, resolve_grade};
use crate::ir::{AnimValue, ArchiveCredit, SceneMeta};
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
            if entry.scene.cinema.is_some() || grade_active {
                let sub = CinemaSliceSubmission {
                    vello_scene: &vello_scene,
                    base_color,
                    cinema: entry.scene.cinema.as_ref(),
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

        // Collect audio SFX cues overlapping this scene
        let mut sfx_cues = Vec::new();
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
        }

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
}
