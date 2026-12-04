pub mod anim;
pub mod audio;
pub mod backdrop;
pub mod cowrie_bundle;
pub mod diagram;
pub mod expr;
pub mod fonts;
pub mod gpu;
pub mod ir;
pub mod layout;
pub mod output;
pub mod render;
pub mod svg_path;
pub mod timeline;
pub mod viz;

use crate::audio::mix_audio_map;
use crate::cowrie_bundle::{
    BUNDLE_KIND_FILM, BUNDLE_KIND_SCENE, BundleTrust, CompiledBundle, SceneCache, SceneCacheMeta,
    compile_json_to_cowrie, compute_scene_cid, load_cowrie_bundle, write_cowrie_bundle,
};
use crate::fonts::FontLibrary;
use crate::gpu::HeadlessGpu;
use crate::ir::SceneIr;
use crate::output::{FfmpegPipe, VideoEncoder, concat_mp4_segments, write_png_rgba};
use crate::render::append_frame_scene;
use crate::timeline::{CompiledFilmTimeline, FilmIr, StaticBackdropCache};
use anyhow::{Context, Result, bail};
use std::collections::{BTreeMap, HashSet};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};
use vello::peniko::Color;
use vello::{AaConfig, Scene};

#[derive(Debug, Clone)]
pub struct RenderConfig {
    pub out_mp4: Option<PathBuf>,
    pub png_dir: Option<PathBuf>,
    pub png_frames: Option<Vec<u32>>,
    pub audio_path: Option<PathBuf>,
    pub cache_dir: Option<PathBuf>,
    pub encoder: VideoEncoder,
    pub preset: String,
    pub cq: u32,
    pub aa_config: AaConfig,
}

#[derive(Debug, Clone)]
pub struct RenderReport {
    pub adapter_name: String,
    pub adapter_backend: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub frames_rendered: usize,
    pub pngs_written: usize,
    pub backdrop_cache_hits: u64,
    pub backdrop_cache_misses: u64,
    pub scene_cache_hits: usize,
    pub scene_cache_misses: usize,
    pub bundle_cid: Option<String>,
    pub audio_mixed_db: Option<(f64, f64)>,
    pub init_time: Duration,
    pub render_time: Duration,
    pub total_time: Duration,
}

impl RenderReport {
    pub fn effective_fps(&self) -> f64 {
        let secs = self.render_time.as_secs_f64();
        if secs > 0.0 {
            self.frames_rendered as f64 / secs
        } else {
            0.0
        }
    }

    pub fn total_fps(&self) -> f64 {
        let secs = self.total_time.as_secs_f64();
        if secs > 0.0 {
            self.frames_rendered as f64 / secs
        } else {
            0.0
        }
    }
}

#[derive(Debug, Clone)]
pub enum LoadedInput {
    Scene {
        ir: SceneIr,
        raw_json: serde_json::Value,
        cid_hex: Option<String>,
        trust: Option<BundleTrust>,
        assets: BTreeMap<String, Vec<u8>>,
    },
    Film {
        ir: FilmIr,
        raw_json: serde_json::Value,
        cid_hex: Option<String>,
        trust: Option<BundleTrust>,
        assets: BTreeMap<String, Vec<u8>>,
    },
}

pub fn load_scene_ir(path: &Path) -> Result<SceneIr> {
    match load_input_ir(path)? {
        LoadedInput::Scene { ir, .. } => Ok(ir),
        LoadedInput::Film { .. } => {
            bail!("{} is a multi-scene Film IR; use `load_input_ir` / `render_input`", path.display())
        }
    }
}

/// Transparently load either a `.json` or canonical `.cowrie` SceneIr or FilmIr.
pub fn load_input_ir(path: &Path) -> Result<LoadedInput> {
    let is_cowrie = path
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("cowrie"))
        || std::fs::read(path)
            .ok()
            .is_some_and(|b| b.len() >= 4 && &b[..4] == b"COWR");

    let (val, cid_hex, trust, assets, explicit_kind) = if is_cowrie {
        let loaded = load_cowrie_bundle(path)
            .with_context(|| format!("Failed loading canonical Cowrie bundle {}", path.display()))?;
        (
            loaded.ir_json,
            Some(loaded.cid_hex),
            Some(loaded.trust),
            loaded.assets,
            Some(loaded.kind),
        )
    } else {
        let raw = std::fs::read_to_string(path)
            .with_context(|| format!("Failed reading IR JSON from {}", path.display()))?;
        let val: serde_json::Value = serde_json::from_str(&raw)
            .with_context(|| format!("Failed parsing IR JSON from {}", path.display()))?;
        (val, None, None, BTreeMap::new(), None)
    };

    let is_film = explicit_kind.as_deref() == Some(BUNDLE_KIND_FILM)
        || (explicit_kind.is_none() && val.get("scenes").and_then(|v| v.as_array()).is_some());

    if is_film {
        let ir: FilmIr = serde_json::from_value(val.clone())
            .with_context(|| format!("Failed deserializing FilmIr from {}", path.display()))?;
        if ir.width == 0 || ir.height == 0 || ir.fps == 0 || ir.scenes.is_empty() {
            bail!("FilmIr requires positive width, height, fps, and at least one scene");
        }
        Ok(LoadedInput::Film {
            ir,
            raw_json: val,
            cid_hex,
            trust,
            assets,
        })
    } else {
        let ir: SceneIr = serde_json::from_value(val.clone())
            .with_context(|| format!("Failed deserializing SceneIr from {}", path.display()))?;
        if ir.canvas.width == 0 || ir.canvas.height == 0 {
            bail!("Canvas width and height must be positive");
        }
        if ir.canvas.fps == 0 || ir.canvas.duration_frames == 0 {
            bail!("Canvas fps and duration_frames must be positive");
        }
        Ok(LoadedInput::Scene {
            ir,
            raw_json: val,
            cid_hex,
            trust,
            assets,
        })
    }
}

/// Compile any JSON SceneIr or FilmIr + optional binary assets into a canonical `.cowrie` bundle.
pub fn compile_ir_file_to_cowrie(
    in_json_path: &Path,
    out_cowrie_path: &Path,
    asset_files: &[(String, PathBuf)],
    trust: BundleTrust,
) -> Result<CompiledBundle> {
    let raw = std::fs::read_to_string(in_json_path)
        .with_context(|| format!("Failed reading {}", in_json_path.display()))?;
    let val: serde_json::Value = serde_json::from_str(&raw)
        .with_context(|| format!("Failed parsing JSON in {}", in_json_path.display()))?;
    let kind = if val.get("scenes").and_then(|v| v.as_array()).is_some() {
        BUNDLE_KIND_FILM
    } else {
        BUNDLE_KIND_SCENE
    };
    let mut assets = BTreeMap::new();
    for (name, apath) in asset_files {
        let data = std::fs::read(apath)
            .with_context(|| format!("Failed reading asset {name} from {}", apath.display()))?;
        assets.insert(name.clone(), data);
    }
    let compiled = compile_json_to_cowrie(&val, kind, &assets, trust)?;
    write_cowrie_bundle(out_cowrie_path, &compiled)?;
    Ok(compiled)
}

/// Dispatch rendering for either a single `SceneIr` or multi-scene `FilmIr`.
pub fn render_input(input: &LoadedInput, cfg: &RenderConfig) -> Result<RenderReport> {
    match input {
        LoadedInput::Scene {
            ir,
            raw_json,
            cid_hex,
            ..
        } => {
            let mut report = render_scene_internal(ir, Some(raw_json), cfg)?;
            if report.bundle_cid.is_none() {
                report.bundle_cid = cid_hex.clone();
            }
            Ok(report)
        }
        LoadedInput::Film {
            ir,
            raw_json,
            cid_hex,
            ..
        } => {
            let mut report = render_film_internal(ir, raw_json, cfg)?;
            if report.bundle_cid.is_none() {
                report.bundle_cid = cid_hex.clone();
            }
            Ok(report)
        }
    }
}

/// Execute headless GPU rendering of `scene_ir` to MP4 (NVENC/x264) and/or PNG stills.
pub fn render_scene(scene_ir: &SceneIr, cfg: &RenderConfig) -> Result<RenderReport> {
    render_scene_internal(scene_ir, None, cfg)
}

fn encoder_tag(cfg: &RenderConfig) -> String {
    let name = match cfg.encoder {
        VideoEncoder::H264Nvenc => "h264_nvenc",
        VideoEncoder::Libx264 => "libx264",
    };
    format!("{name}:{}:cq{}", cfg.preset, cfg.cq)
}

fn render_scene_internal(
    scene_ir: &SceneIr,
    raw_json_opt: Option<&serde_json::Value>,
    cfg: &RenderConfig,
) -> Result<RenderReport> {
    if cfg.out_mp4.is_none() && cfg.png_dir.is_none() {
        bail!("Specify at least one output: `--out <file.mp4>` and/or `--png-dir <dir>`");
    }

    let total_start = Instant::now();
    let width = scene_ir.canvas.width;
    let height = scene_ir.canvas.height;
    let fps = scene_ir.canvas.fps;
    let duration = scene_ir.canvas.duration_frames;

    // Canonical Cowrie single-scene cache lookup (when MP4-only & cache_dir enabled)
    let scene_cid = if cfg.cache_dir.is_some() {
        let owned;
        let val = match raw_json_opt {
            Some(v) => v,
            None => {
                owned = serde_json::to_value(scene_ir)?;
                &owned
            }
        };
        let fp = BTreeMap::new();
        Some(compute_scene_cid(val, width, height, fps, &encoder_tag(cfg), &fp)?)
    } else {
        None
    };

    if let (Some(cdir), Some(cid), Some(out_mp4)) = (&cfg.cache_dir, &scene_cid, &cfg.out_mp4)
        && cfg.png_dir.is_none()
    {
        let cache = SceneCache::new(cdir.clone());
        if let Some(hit_mp4) = cache.lookup_segment(cid) {
            if let Some(ap) = cfg.audio_path.as_deref() {
                concat_mp4_segments(&[hit_mp4], Some(ap), out_mp4)?;
            } else {
                if let Some(parent) = out_mp4.parent()
                    && !parent.as_os_str().is_empty()
                {
                    std::fs::create_dir_all(parent)?;
                }
                std::fs::copy(&hit_mp4, out_mp4)?;
            }
            let elapsed = total_start.elapsed();
            return Ok(RenderReport {
                adapter_name: "Cowrie SceneCache (instant hit)".to_string(),
                adapter_backend: "SHA-256 CID".to_string(),
                width,
                height,
                fps,
                frames_rendered: duration as usize,
                pngs_written: 0,
                backdrop_cache_hits: 0,
                backdrop_cache_misses: 0,
                scene_cache_hits: 1,
                scene_cache_misses: 0,
                bundle_cid: Some(cid.clone()),
                audio_mixed_db: None,
                init_time: Duration::ZERO,
                render_time: elapsed,
                total_time: elapsed,
            });
        }
    }

    let mut png_set: HashSet<u32> = HashSet::new();
    let frames_to_render: Vec<u32> = if cfg.out_mp4.is_some() {
        if let Some(list) = &cfg.png_frames {
            for &f in list {
                if f < duration {
                    png_set.insert(f);
                }
            }
        } else if cfg.png_dir.is_some() {
            for f in 0..duration {
                png_set.insert(f);
            }
        }
        (0..duration).collect()
    } else {
        let list: Vec<u32> = if let Some(selected) = &cfg.png_frames {
            selected.iter().copied().filter(|&f| f < duration).collect()
        } else {
            (0..duration).collect()
        };
        for &f in &list {
            png_set.insert(f);
        }
        list
    };

    if frames_to_render.is_empty() {
        bail!("No valid frames selected within duration_frames={duration}");
    }

    let mut gpu = HeadlessGpu::new(width, height, cfg.aa_config)?;
    let mut fonts = FontLibrary::new(scene_ir.fonts.clone());
    let mut backdrop_cache = StaticBackdropCache::new();

    // If caching is enabled and audio is separate, render clean video segment first then store & mux
    let mut ffmpeg = match &cfg.out_mp4 {
        Some(mp4_path) => Some(FfmpegPipe::spawn_with_audio(
            mp4_path,
            width,
            height,
            fps,
            cfg.encoder,
            &cfg.preset,
            cfg.cq,
            cfg.audio_path.as_deref(),
        )?),
        None => None,
    };

    if let Some(dir) = &cfg.png_dir {
        std::fs::create_dir_all(dir)
            .with_context(|| format!("Failed creating PNG directory {}", dir.display()))?;
    }

    let init_time = total_start.elapsed();
    let render_start = Instant::now();

    let mut scene = Scene::new();
    let frame_bytes = (width as usize) * (height as usize) * 4;
    let mut rgba_buf = vec![0u8; frame_bytes];
    let mut pngs_written = 0usize;
    let digits = duration.to_string().len().max(3);
    let mut prev_slot: Option<(usize, u32)> = None;

    for (i, &frame_idx) in frames_to_render.iter().enumerate() {
        let slot = i % 2;
        scene.reset();
        let base_color = append_frame_scene(
            scene_ir,
            &mut fonts,
            frame_idx,
            &mut scene,
            Some("main_scene"),
            Some(&mut backdrop_cache),
            1.0,
            None,
        )?;
        gpu.submit_frame(slot, &scene, base_color)?;

        if let Some((pslot, pframe)) = prev_slot {
            gpu.readback_frame(pslot, &mut rgba_buf)?;
            if let Some(pipe) = ffmpeg.as_mut() {
                pipe.write_frame(&rgba_buf)?;
            }
            if let Some(dir) = &cfg.png_dir
                && png_set.contains(&pframe)
            {
                let path = dir.join(format!("frame_{pframe:0digits$}.png"));
                write_png_rgba(&path, width, height, &rgba_buf)?;
                pngs_written += 1;
            }
        }
        prev_slot = Some((slot, frame_idx));
    }

    if let Some((pslot, pframe)) = prev_slot {
        gpu.readback_frame(pslot, &mut rgba_buf)?;
        if let Some(pipe) = ffmpeg.as_mut() {
            pipe.write_frame(&rgba_buf)?;
        }
        if let Some(dir) = &cfg.png_dir
            && png_set.contains(&pframe)
        {
            let path = dir.join(format!("frame_{pframe:0digits$}.png"));
            write_png_rgba(&path, width, height, &rgba_buf)?;
            pngs_written += 1;
        }
    }

    if let Some(pipe) = ffmpeg {
        pipe.finish()?;
    }

    let mut scene_cache_misses = 0usize;
    if let (Some(cdir), Some(cid), Some(out_mp4)) = (&cfg.cache_dir, &scene_cid, &cfg.out_mp4) {
        let cache = SceneCache::new(cdir.clone());
        let meta = SceneCacheMeta::new("scene", width, height, fps, duration, encoder_tag(cfg));
        cache.store_segment(cid, out_mp4, &meta)?;
        scene_cache_misses = 1;
    }

    let render_time = render_start.elapsed();
    let total_time = total_start.elapsed();

    Ok(RenderReport {
        adapter_name: gpu.adapter_name,
        adapter_backend: gpu.adapter_backend,
        width,
        height,
        fps,
        frames_rendered: frames_to_render.len(),
        pngs_written,
        backdrop_cache_hits: backdrop_cache.hits(),
        backdrop_cache_misses: backdrop_cache.misses(),
        scene_cache_hits: 0,
        scene_cache_misses,
        bundle_cid: scene_cid,
        audio_mixed_db: None,
        init_time,
        render_time,
        total_time,
    })
}

/// Render a multi-scene `FilmIr` with `fframes`-style overlaps/transitions, static GPU backdrop
/// caching, native Rust 48 kHz audio mixing, and canonical Cowrie CID caching.
fn render_film_internal(
    film: &FilmIr,
    raw_json: &serde_json::Value,
    cfg: &RenderConfig,
) -> Result<RenderReport> {
    if cfg.out_mp4.is_none() && cfg.png_dir.is_none() {
        bail!("Specify at least one output: `--out <file.mp4>` and/or `--png-dir <dir>`");
    }

    let total_start = Instant::now();
    let compiled = CompiledFilmTimeline::compile(film)?;
    let width = compiled.width;
    let height = compiled.height;
    let fps = compiled.fps;
    let duration = compiled.total_frames;

    // Resolve audio: explicit CLI --audio > film.audio_path > built-in Rust AudioMapSpec synthesis!
    let mut temp_audio_wav: Option<PathBuf> = None;
    let mut audio_mixed_db: Option<(f64, f64)> = None;
    let resolved_audio: Option<PathBuf> = if let Some(ap) = &cfg.audio_path {
        Some(ap.clone())
    } else if let Some(ap) = &film.audio_path {
        Some(PathBuf::from(ap))
    } else if let Some(amap) = &film.audio_map {
        let wav_path = cfg
            .out_mp4
            .as_ref()
            .map(|p| p.with_extension("mixed_audio.wav"))
            .unwrap_or_else(|| PathBuf::from("/var/tmp/vello-motion-target/film_audio_mix.wav"));
        let stats = mix_audio_map(amap, &wav_path)?;
        audio_mixed_db = Some((stats.mean_db, stats.peak_db));
        temp_audio_wav = Some(wav_path.clone());
        Some(wav_path)
    } else {
        None
    };

    // Canonical Cowrie full-film CID check when --cache-dir is set
    let film_cid = if cfg.cache_dir.is_some() {
        let fp = BTreeMap::new();
        Some(compute_scene_cid(raw_json, width, height, fps, &encoder_tag(cfg), &fp)?)
    } else {
        None
    };

    if let (Some(cdir), Some(cid), Some(out_mp4)) = (&cfg.cache_dir, &film_cid, &cfg.out_mp4)
        && cfg.png_dir.is_none()
    {
        let cache = SceneCache::new(cdir.clone());
        if let Some(hit_mp4) = cache.lookup_segment(cid) {
            if let Some(parent) = out_mp4.parent()
                && !parent.as_os_str().is_empty()
            {
                std::fs::create_dir_all(parent)?;
            }
            std::fs::copy(&hit_mp4, out_mp4)?;
            if let Some(tmp) = temp_audio_wav {
                let _ = std::fs::remove_file(tmp);
            }
            let elapsed = total_start.elapsed();
            return Ok(RenderReport {
                adapter_name: "Cowrie SceneCache (instant hit)".to_string(),
                adapter_backend: "SHA-256 CID".to_string(),
                width,
                height,
                fps,
                frames_rendered: duration as usize,
                pngs_written: 0,
                backdrop_cache_hits: 0,
                backdrop_cache_misses: 0,
                scene_cache_hits: film.scenes.len(),
                scene_cache_misses: 0,
                bundle_cid: Some(cid.clone()),
                audio_mixed_db,
                init_time: Duration::ZERO,
                render_time: elapsed,
                total_time: elapsed,
            });
        }
    }

    let mut png_set: HashSet<u32> = HashSet::new();
    let frames_to_render: Vec<u32> = if cfg.out_mp4.is_some() {
        if let Some(list) = &cfg.png_frames {
            for &f in list {
                if f < duration {
                    png_set.insert(f);
                }
            }
        } else if cfg.png_dir.is_some() {
            for f in 0..duration {
                png_set.insert(f);
            }
        }
        (0..duration).collect()
    } else {
        let list: Vec<u32> = if let Some(selected) = &cfg.png_frames {
            selected.iter().copied().filter(|&f| f < duration).collect()
        } else {
            (0..duration).collect()
        };
        for &f in &list {
            png_set.insert(f);
        }
        list
    };

    if frames_to_render.is_empty() {
        bail!("No valid frames selected within film duration={duration}");
    }

    let mut gpu = HeadlessGpu::new(width, height, cfg.aa_config)?;
    let mut merged_fonts = std::collections::HashMap::new();
    for entry in &film.scenes {
        for (k, v) in &entry.scene.fonts {
            merged_fonts.insert(k.clone(), v.clone());
        }
    }
    let mut fonts = FontLibrary::new(merged_fonts);
    let mut backdrop_cache = StaticBackdropCache::new();

    let mut ffmpeg = match &cfg.out_mp4 {
        Some(mp4_path) => Some(FfmpegPipe::spawn_with_audio(
            mp4_path,
            width,
            height,
            fps,
            cfg.encoder,
            &cfg.preset,
            cfg.cq,
            resolved_audio.as_deref(),
        )?),
        None => None,
    };

    if let Some(dir) = &cfg.png_dir {
        std::fs::create_dir_all(dir)?;
    }

    let init_time = total_start.elapsed();
    let render_start = Instant::now();

    let mut scene = Scene::new();
    let frame_bytes = (width as usize) * (height as usize) * 4;
    let mut rgba_buf = vec![0u8; frame_bytes];
    let mut pngs_written = 0usize;
    let digits = duration.to_string().len().max(3);
    let mut prev_slot: Option<(usize, u32)> = None;

    for (i, &global_frame) in frames_to_render.iter().enumerate() {
        let slot = i % 2;
        scene.reset();
        let active = compiled.active_scenes_at(global_frame);
        let mut base_color = Color::from_rgba8(11, 16, 27, 255);
        for (s_i, slice) in active.iter().enumerate() {
            let entry = &film.scenes[slice.scene_index];
            let bc = append_frame_scene(
                &entry.scene,
                &mut fonts,
                slice.local_frame,
                &mut scene,
                Some(&entry.id),
                Some(&mut backdrop_cache),
                slice.alpha,
                slice.clip_x_norm,
            )?;
            if s_i == 0 {
                base_color = bc;
            }
        }
        gpu.submit_frame(slot, &scene, base_color)?;

        if let Some((pslot, pframe)) = prev_slot {
            gpu.readback_frame(pslot, &mut rgba_buf)?;
            if let Some(pipe) = ffmpeg.as_mut() {
                pipe.write_frame(&rgba_buf)?;
            }
            if let Some(dir) = &cfg.png_dir
                && png_set.contains(&pframe)
            {
                let path = dir.join(format!("frame_{pframe:0digits$}.png"));
                write_png_rgba(&path, width, height, &rgba_buf)?;
                pngs_written += 1;
            }
        }
        prev_slot = Some((slot, global_frame));
    }

    if let Some((pslot, pframe)) = prev_slot {
        gpu.readback_frame(pslot, &mut rgba_buf)?;
        if let Some(pipe) = ffmpeg.as_mut() {
            pipe.write_frame(&rgba_buf)?;
        }
        if let Some(dir) = &cfg.png_dir
            && png_set.contains(&pframe)
        {
            let path = dir.join(format!("frame_{pframe:0digits$}.png"));
            write_png_rgba(&path, width, height, &rgba_buf)?;
            pngs_written += 1;
        }
    }

    if let Some(pipe) = ffmpeg {
        pipe.finish()?;
    }

    let mut scene_cache_misses = 0usize;
    if let (Some(cdir), Some(cid), Some(out_mp4)) = (&cfg.cache_dir, &film_cid, &cfg.out_mp4) {
        let cache = SceneCache::new(cdir.clone());
        let meta = SceneCacheMeta::new("film", width, height, fps, duration, encoder_tag(cfg));
        cache.store_segment(cid, out_mp4, &meta)?;
        scene_cache_misses = film.scenes.len();
    }

    if let Some(tmp) = temp_audio_wav {
        let _ = std::fs::remove_file(tmp);
    }

    let render_time = render_start.elapsed();
    let total_time = total_start.elapsed();

    Ok(RenderReport {
        adapter_name: gpu.adapter_name,
        adapter_backend: gpu.adapter_backend,
        width,
        height,
        fps,
        frames_rendered: frames_to_render.len(),
        pngs_written,
        backdrop_cache_hits: backdrop_cache.hits(),
        backdrop_cache_misses: backdrop_cache.misses(),
        scene_cache_hits: 0,
        scene_cache_misses,
        bundle_cid: film_cid,
        audio_mixed_db,
        init_time,
        render_time,
        total_time,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::anim::{apply_easing, eval_anim, eval_color_rgba};
    use crate::ir::{AnimValue, ColorTrack, Easing, InterpolateConfig, SpringConfig};
    use crate::render::build_frame_scene;
    use crate::svg_path::{build_arrowhead, parse_svg_path, trim_bez_path};

    #[test]
    fn anim_spring_and_interpolate_converge() {
        let sp = AnimValue::Spring {
            spring: SpringConfig {
                from: 0.0,
                to: 100.0,
                start_frame: 10.0,
                stiffness: 180.0,
                damping: 20.0,
                mass: 1.0,
                initial_velocity: 0.0,
            },
        };
        assert_eq!(eval_anim(&sp, 0.0, 30.0), 0.0);
        assert_eq!(eval_anim(&sp, 10.0, 30.0), 0.0);
        let mid = eval_anim(&sp, 20.0, 30.0);
        assert!(mid > 40.0 && mid < 120.0, "unexpected spring mid={mid}");
        let end = eval_anim(&sp, 120.0, 30.0);
        assert!((end - 100.0).abs() < 0.05, "spring did not settle: {end}");

        let interp = AnimValue::Interpolate(InterpolateConfig {
            input: vec![10.0, 30.0],
            output: vec![45.0, 17.0],
            easing: Easing::EaseInOutCubic,
            clamp: true,
        });
        assert_eq!(eval_anim(&interp, 0.0, 30.0), 45.0);
        assert!((eval_anim(&interp, 20.0, 30.0) - 31.0).abs() < 1e-6);
        assert_eq!(eval_anim(&interp, 50.0, 30.0), 17.0);
        assert!((apply_easing(Easing::EaseOutCubic, 0.5) - 0.875).abs() < 1e-6);

        let c = eval_color_rgba(&ColorTrack::Static("#38BDF880".to_string()), 0.0);
        assert!((c.r - 56.0 / 255.0).abs() < 1e-3);
        assert!((c.a - 128.0 / 255.0).abs() < 1e-3);
    }

    #[test]
    fn svg_path_parse_trim_and_arrowhead() {
        let bez = parse_svg_path("M 0 0 C 50 0, 50 100, 100 100");
        let trimmed = trim_bez_path(&bez, 0.0, 0.5);
        assert!(trimmed.end_tip.is_some());
        let (tip, dir) = trimmed.end_tip.unwrap();
        assert!((tip.x - 50.0).abs() < 2.0 && (tip.y - 50.0).abs() < 2.0);
        let head = build_arrowhead(tip, dir, 12.0);
        assert!(head.elements().len() >= 4);
    }

    #[test]
    fn scene_ir_layout_and_vello_encoding_smoke() {
        let json = r##"{
            "version": 1,
            "canvas": { "width": 1280, "height": 720, "fps": 30, "duration_frames": 30, "bg_color": "#090E1A" },
            "backdrops": [
                { "type": "dot_grid", "spacing": 32, "radius": 1.0, "color": "#FFFFFF22" }
            ],
            "nodes": [
                {
                    "type": "flex_box",
                    "style": { "width": 1280, "height": 720, "padding": 40, "gap": 20 },
                    "children": [
                        { "type": "highlighter_span", "text": "Hello Vello", "font_family": "serif", "font_size": 40, "text_color": "#FFFFFF", "progress": 0.75 },
                        { "type": "text", "text": "Frame {{ frame }} · 0x{{ hex(10, 2) }}", "font_family": "sans", "font_size": 24, "color": "@math.blue" },
                        {
                            "type": "byte_strip",
                            "cells": [
                                { "label": "0A", "sublabel": "tag", "fill": "#113A54", "text_color": "#FFFFFF" },
                                { "label": "08", "sublabel": "len", "fill": "#0F3148", "text_color": "#FFFFFF", "cut": 0.5 }
                            ]
                        },
                        { "type": "progress_bar", "style": { "width": 600, "height": 8 }, "progress": 0.5, "track_color": "#1E293B", "fill_color": "#38BDF8" }
                    ]
                }
            ]
        }"##;
        let ir: SceneIr = serde_json::from_str(json).expect("parse inline SceneIr");
        let mut fonts = FontLibrary::new(ir.fonts.clone());
        let mut scene = Scene::new();
        let base = build_frame_scene(&ir, &mut fonts, 15, &mut scene).expect("build frame scene");
        assert!(base.components[3] > 0.99);
        assert!(!scene.encoding().is_empty());
    }
}
