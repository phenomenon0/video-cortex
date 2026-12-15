use anyhow::{Result, bail};
use clap::{Parser, Subcommand, ValueEnum};
use std::path::{Path, PathBuf};
use vello::AaConfig;
use vello_motion::assets::AssetLibrary;
use vello_motion::captions::{CaptionConfig, CaptionStyle, apply_word_captions_to_film};
use vello_motion::catalog::{
    build_engine_catalog, format_catalog_human, pick_film_scene_for_preview,
    render_look_specimen_from_image, render_look_specimen_sheet,
};
use vello_motion::cowrie_bundle::BundleTrust;
use vello_motion::fonts::FontLibrary;
use vello_motion::gpu::HeadlessGpu;
use vello_motion::grade::{CinemaGradeConfig, validate_grade_and_lut};
use vello_motion::ir::AnimValue;
use vello_motion::mcp::run_mcp_stdio;
use vello_motion::layout::compute_scene_layout_with_assets;
use vello_motion::output::VideoEncoder;
use vello_motion::scaffold::{ScaffoldConfig, scaffold_project};
use vello_motion::shader_fx::{
    ShaderLayerConfig, resolve_shader_source, transpile_glsl_to_wgsl,
};
use vello_motion::storyboard::{
    StoryboardConfig, apply_direction_to_film, generate_storyboard, load_direction_overrides,
    wrap_scene_as_film,
};
use vello_motion::timeline::CompiledFilmTimeline;
use vello_motion::{
    LoadedInput, RenderConfig, compile_ir_file_to_cowrie, load_input_ir, render_input,
    render_shader_still_png,
};

#[derive(Parser, Debug)]
#[command(
    name = "vello-motion",
    version,
    about = "Standalone headless GPU 2D motion-graphics renderer (Vello Vulkan + Taffy + Skrifa + Cowrie canonical bundles + svg-os diagrams + fframes timeline/audio + FFmpeg NVENC)"
)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand, Debug)]
enum Commands {
    /// Compile a Scene or Film JSON IR (+ optional binary assets) into a canonical `.cowrie` bundle.
    Compile {
        /// Input declarative Scene or Film JSON IR file.
        #[arg(long = "in")]
        input: PathBuf,

        /// Output canonical `.cowrie` bundle path.
        #[arg(long)]
        out: PathBuf,

        /// Optional binary assets to embed natively (`name=path`, repeatable; zero Base64 overhead).
        #[arg(long = "asset")]
        assets: Vec<String>,

        /// Mark bundle with `UNTRUSTED_EXT` + `BIT_TAINTED` (enforces fail-closed host-path blocking on load).
        #[arg(long)]
        untrusted: bool,
    },

    /// Render a `.json` or canonical `.cowrie` Scene/Film IR to MP4 (NVENC/x264) and/or PNG stills.
    Render {
        /// Path to declarative `.json` or canonical `.cowrie` Scene/Film IR.
        #[arg(long)]
        ir: PathBuf,

        /// Output MP4 file path (streams raw RGBA directly into ffmpeg).
        #[arg(long)]
        out: Option<PathBuf>,

        /// Optional external audio track (WAV/MP3) to mux in one pass into the output MP4.
        #[arg(long)]
        audio: Option<PathBuf>,

        /// Optional Cowrie canonical CID cache directory for instant zero-reencode repeat hits.
        #[arg(long)]
        cache_dir: Option<PathBuf>,

        /// Output directory for PNG still frames.
        #[arg(long, alias = "png-frames")]
        png_dir: Option<PathBuf>,

        /// Comma-separated list of frame indices to save as PNG (e.g. `20,80,135`).
        #[arg(long, value_delimiter = ',')]
        frames: Option<Vec<u32>>,

        /// Video encoder (`nvenc` for NVIDIA hardware h264_nvenc, or `libx264`).
        #[arg(long, value_enum, default_value_t = EncoderArg::Nvenc)]
        encoder: EncoderArg,

        /// Encoder preset (`p5` for h264_nvenc, `medium` for libx264).
        #[arg(long)]
        preset: Option<String>,

        /// Constant quality target (`-cq` for nvenc, `-crf` for libx264).
        #[arg(long, default_value_t = 18)]
        cq: u32,

        /// Vello GPU anti-aliasing mode.
        #[arg(long, value_enum, default_value_t = AaArg::Area)]
        aa: AaArg,
    },

    /// Validate a `.json` or canonical `.cowrie` Scene/Film IR, trust gate, fonts, and layout (CPU-only).
    Validate {
        /// Path to `.json` or `.cowrie` IR file.
        #[arg(long)]
        ir: PathBuf,
    },

    /// Generate a fast GPU-rendered Visual Storyboard (PNG keyframes, contact sheet & interactive Direction UI),
    /// optionally applying exported `direction.json` overrides before final render.
    Storyboard {
        /// Path to declarative `.json` or canonical `.cowrie` Scene/Film IR.
        #[arg(long)]
        ir: PathBuf,

        /// Output directory for `index.html`, `storyboard.json`, `storyboard_sheet.png`, and `frames/`.
        #[arg(long)]
        out_dir: PathBuf,

        /// Optional film title shown in the Storyboard UI.
        #[arg(long)]
        title: Option<String>,

        /// Preview image width in pixels (height scales proportionally; default 480).
        #[arg(long, default_value_t = 480)]
        preview_width: u32,

        /// Representative keyframes rendered per scene (1..=3: Entry, Hero, Exit).
        #[arg(long, default_value_t = 3)]
        frames_per_scene: usize,

        /// Optional explicit path for the stitched contact sheet PNG.
        #[arg(long)]
        sheet: Option<PathBuf>,

        /// Optional explicit path for the self-contained interactive Storyboard HTML studio.
        #[arg(long)]
        html: Option<PathBuf>,

        /// Optional `direction.json` exported from the Storyboard UI to apply before previewing.
        #[arg(long)]
        apply_direction: Option<PathBuf>,

        /// When `--apply-direction` is set, write the directed `FilmIr` JSON to this path.
        #[arg(long)]
        out_ir: Option<PathBuf>,

        /// Drop scenes marked `status: "cut"` when applying direction overrides.
        #[arg(long)]
        drop_cut: bool,

        /// Vello GPU anti-aliasing mode.
        #[arg(long, value_enum, default_value_t = AaArg::Area)]
        aa: AaArg,
    },

    /// List every look preset, Vizvim film stock, GPU transition, audio DSP cue & Foley SFX
    /// (use `--json` for machine-readable agent discovery).
    Catalog {
        /// Emit full machine-readable JSON for AI agent introspection.
        #[arg(long)]
        json: bool,

        /// Filter to a category: `all`, `looks`, `transitions`, `audio`, `stocks`, `gauges`,
        /// `tone_mappers`, `video_formats`, `editorial`, `mattes`, `sfx`.
        #[arg(long)]
        category: Option<String>,

        /// Search substring across IDs, descriptions, use cases, and mood tags.
        #[arg(long)]
        search: Option<String>,
    },

    /// Render a visual GPU Look Specimen Contact Sheet PNG comparing multiple Look Presets
    /// on EITHER a Scene/Film IR (`--ir`) OR a raw Moodboard reference photo (`--image`).
    PreviewLooks {
        /// Path to declarative `.json` or canonical `.cowrie` Scene/Film IR.
        #[arg(long)]
        ir: Option<PathBuf>,

        /// Path to a raw PNG/JPEG/WebP reference photo (for Pre-Production Moodboards — no FilmIr required!).
        #[arg(long)]
        image: Option<PathBuf>,

        /// Output PNG contact sheet path (e.g. `/var/tmp/looks_sheet.png`).
        #[arg(long)]
        out: PathBuf,

        /// Scene index (0-based) when `--ir` is a multi-scene FilmIr.
        #[arg(long, default_value_t = 0)]
        scene_index: usize,

        /// Local frame index inside the selected scene (default: hero midpoint).
        #[arg(long)]
        frame: Option<u32>,

        /// Optional comma-separated list of look preset IDs (default: `original` + all 16 looks).
        #[arg(long, value_delimiter = ',')]
        looks: Option<Vec<String>>,

        /// Width of each look tile in pixels (default 320).
        #[arg(long, default_value_t = 320)]
        tile_width: u32,

        /// Vello GPU anti-aliasing mode.
        #[arg(long, value_enum, default_value_t = AaArg::Area)]
        aa: AaArg,
    },

    /// Run the native zero-dependency stdio JSON-RPC 2.0 MCP server for AI agent tool discovery.
    Mcp,

    /// Launch the unified live Video Cortex Production Studio (Stage 1 Moodboard, Stage 2 Storyboard,
    /// live GPU Look Specimens, and 1-click NVENC Render + Broadcast QA server).
    Studio {
        /// Project / Visual Lab workspace directory containing `moodboard/`, `storyboard/`, and renders.
        #[arg(long)]
        project_dir: PathBuf,

        /// Source FilmIr JSON or `.cowrie` path (optional; auto-detected inside `--project-dir` if omitted).
        #[arg(long)]
        ir: Option<PathBuf>,

        /// Host bind address (default `0.0.0.0`).
        #[arg(long, default_value = "0.0.0.0")]
        host: String,

        /// HTTP port (default `8798`).
        #[arg(long, default_value_t = 8798)]
        port: u16,

        /// Project title displayed in the Studio hub.
        #[arg(long)]
        title: Option<String>,
    },

    /// Scaffold a clean, ready-to-direct Video Cortex film workspace (cast script, JSX, FilmIr, assets/moodboard/storyboard).
    New {
        /// Target project directory to create or populate.
        out_dir: PathBuf,

        /// Project / film title.
        #[arg(long, default_value = "Untitled Video Cortex Film")]
        title: String,

        /// Aspect ratio (`9:16`, `16:9`, or `1:1`).
        #[arg(long, default_value = "9:16")]
        aspect: String,

        /// Target frames per second (default `30`).
        #[arg(long, default_value_t = 30)]
        fps: u32,
    },

    /// Burn animated word-synced documentary captions from a `timeline.json` into a FilmIr JSON.
    Captions {
        /// Input FilmIr JSON or `.cowrie` path.
        #[arg(long)]
        ir: PathBuf,

        /// Path to `timeline.json` containing per-scene `words[]` timing cues (from `voice_cast.py` or Whisper).
        #[arg(long)]
        timeline: PathBuf,

        /// Output path for the captioned FilmIr JSON.
        #[arg(long)]
        out: PathBuf,

        /// Caption style (`editorial_karaoke`, `minimal_subtitle`, or `cinema_lower_third`).
        #[arg(long, default_value = "editorial_karaoke")]
        style: String,

        /// Max words per caption chunk (default `4`).
        #[arg(long, default_value_t = 4)]
        max_words: usize,

        /// Optional font size override in pixels.
        #[arg(long)]
        font_size: Option<f64>,
    },

    /// Browse, inspect, validate (Naga 30 -> WGSL), preview (headless Vulkan RTX GPU), or bundle
    /// GLSL ES 3.00 / Shadertoy / WGSL procedural shaders from the 1,001-study gallery or custom files.
    Shader {
        #[command(subcommand)]
        command: ShaderCommands,
    },

    /// Probe headless Vulkan GPU adapter without opening any window.
    Info,
}

#[derive(Subcommand, Debug)]
enum ShaderCommands {
    /// List or search the 1,001-study Shader Reference Library (`shaders/gallery/`).
    List {
        /// Optional collection slug filter (e.g. `mechanical`, `fluids`, `showcases`).
        #[arg(long)]
        collection: Option<String>,

        /// Optional keyword search across titles, tags, collections, and uniforms.
        #[arg(long)]
        search: Option<String>,

        /// Optional dialect filter (`glsl_study`, `shadertoy`, `wgsl`).
        #[arg(long)]
        dialect: Option<String>,

        /// Max entries to return (default `50`).
        #[arg(long, default_value_t = 50)]
        limit: usize,

        /// Emit machine-readable JSON.
        #[arg(long)]
        json: bool,
    },

    /// Inspect a gallery shader (`shader://<collection>/<slug>` or `<collection>/<slug>`) or local `.glsl`/`.wgsl` file.
    Inspect {
        /// Shader ID, `shader://` URI, or local `.glsl`/`.wgsl` path.
        target: String,

        /// Emit machine-readable JSON.
        #[arg(long)]
        json: bool,
    },

    /// Compile and validate a GLSL ES 3.00 / Shadertoy / WGSL shader via Naga 30 (CPU-only, zero browser).
    Validate {
        /// Shader ID, `shader://` URI, or local `.glsl`/`.wgsl` path.
        target: String,

        /// Emit machine-readable JSON.
        #[arg(long)]
        json: bool,
    },

    /// Render a single headless Vulkan GPU preview PNG of a shader with optional Vizvim film look & uniforms.
    Preview {
        /// Input shader file path, `shader://<collection>/<slug>`, or `<collection>/<slug>`.
        #[arg(long = "in")]
        input: String,

        /// Output PNG path.
        #[arg(long)]
        out: PathBuf,

        /// Playback time in seconds (default `1.2`).
        #[arg(long, default_value_t = 1.2)]
        time: f64,

        /// Render width in pixels (default `640`).
        #[arg(long, default_value_t = 640)]
        width: u32,

        /// Render height in pixels (default `480`).
        #[arg(long, default_value_t = 480)]
        height: u32,

        /// Optional Vizvim / AgX Look preset (e.g. `kodak_500t`, `barry_lyndon`, `noir_35mm`).
        #[arg(long)]
        look: Option<String>,

        /// Optional custom uniform overrides (`name=value`, repeatable, e.g. `--uniform uOpen=0.5`).
        #[arg(long = "uniform")]
        uniforms: Vec<String>,

        /// Disable Shadertoy/WebGL2 bottom-left Y-flip.
        #[arg(long)]
        no_y_flip: bool,

        /// Emit machine-readable JSON report.
        #[arg(long)]
        json: bool,
    },

    /// Bundle a custom GLSL shader referencing `shader-art-coding` library helpers into standalone GLSL.
    Bundle {
        /// Input custom `.glsl` sketch path.
        #[arg(long = "in")]
        input: PathBuf,

        /// Output standalone bundled `.glsl` path.
        #[arg(long)]
        out: PathBuf,

        /// Emit machine-readable JSON.
        #[arg(long)]
        json: bool,
    },
}

#[derive(ValueEnum, Debug, Clone, Copy)]
enum EncoderArg {
    Nvenc,
    Libx264,
}

#[derive(ValueEnum, Debug, Clone, Copy)]
enum AaArg {
    Area,
    Msaa8,
    Msaa16,
}

fn parse_asset_arg(raw: &str) -> Result<(String, PathBuf)> {
    let Some((name, path)) = raw.split_once('=') else {
        bail!("Invalid --asset '{raw}': expected `name=/path/to/file`");
    };
    if name.trim().is_empty() || path.trim().is_empty() {
        bail!("Invalid --asset '{raw}': both name and path must be non-empty");
    }
    Ok((name.trim().to_string(), PathBuf::from(path.trim())))
}

fn find_plugin_tool(script_name: &str) -> Result<PathBuf> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Ok(env_dir) = std::env::var("VIDEO_CORTEX_PLUGIN_DIR") {
        candidates.push(PathBuf::from(env_dir).join("tools").join(script_name));
    }
    candidates.push(PathBuf::from("/home/omen/video-cortex/plugin/tools").join(script_name));
    candidates.push(PathBuf::from("plugin/tools").join(script_name));
    candidates.into_iter().find(|p| p.is_file()).ok_or_else(|| {
        anyhow::anyhow!(
            "Could not locate plugin/tools/{script_name} (set VIDEO_CORTEX_PLUGIN_DIR)"
        )
    })
}

fn shader_config_from_target(target: &str) -> ShaderLayerConfig {
    let t = target.trim();
    let src = if t.starts_with("shader://")
        || t.starts_with("asset://")
        || Path::new(t).exists()
        || t.ends_with(".glsl")
        || t.ends_with(".frag")
        || t.ends_with(".wgsl")
    {
        t.to_string()
    } else {
        format!("shader://{t}")
    };
    ShaderLayerConfig {
        src,
        ..ShaderLayerConfig::default()
    }
}

fn parse_uniform_arg(raw: &str) -> Result<(String, f64)> {
    let Some((k, v)) = raw.split_once('=') else {
        bail!("Invalid --uniform '{raw}': expected `name=number`");
    };
    let key = k.trim();
    if key.is_empty() {
        bail!("Invalid --uniform '{raw}': uniform name is empty");
    }
    let val_str = v.trim();
    let val = if val_str.eq_ignore_ascii_case("true") {
        1.0
    } else if val_str.eq_ignore_ascii_case("false") {
        0.0
    } else {
        val_str
            .parse::<f64>()
            .map_err(|e| anyhow::anyhow!("Invalid numeric value in --uniform '{raw}': {e}"))?
    };
    if !val.is_finite() {
        bail!("Non-finite value in --uniform '{raw}'");
    }
    Ok((key.to_string(), val))
}

fn main() -> Result<()> {
    let cli = Cli::parse();

    match cli.command {
        Commands::Compile {
            input,
            out,
            assets,
            untrusted,
        } => {
            let mut asset_pairs = Vec::with_capacity(assets.len());
            for raw in &assets {
                asset_pairs.push(parse_asset_arg(raw)?);
            }
            let trust = if untrusted {
                BundleTrust::untrusted()
            } else {
                BundleTrust::trusted()
            };
            let compiled = compile_ir_file_to_cowrie(&input, &out, &asset_pairs, trust)?;
            let ratio = if compiled.json_bytes_len > 0 {
                (compiled.cowrie_bytes_len as f64) / (compiled.json_bytes_len as f64) * 100.0
            } else {
                100.0
            };
            println!("vello-motion compile OK (canonical COWR)");
            println!("  input:  {} ({} B JSON)", input.display(), compiled.json_bytes_len);
            println!(
                "  output: {} ({} B canonical Cowrie · {:.1}%)",
                out.display(),
                compiled.cowrie_bytes_len,
                ratio
            );
            println!("  cid:    {}", compiled.cid_hex);
            println!("  assets: {} embedded | trust: {}", asset_pairs.len(), trust.authority_label());
        }
        Commands::Render {
            ir,
            out,
            audio,
            cache_dir,
            png_dir,
            frames,
            encoder,
            preset,
            cq,
            aa,
        } => {
            if out.is_none() && png_dir.is_none() {
                bail!("Provide at least `--out <path.mp4>` or `--png-dir <dir>`");
            }
            let loaded = load_input_ir(&ir)?;
            let enc = match encoder {
                EncoderArg::Nvenc => VideoEncoder::H264Nvenc,
                EncoderArg::Libx264 => VideoEncoder::Libx264,
            };
            let resolved_preset = preset.unwrap_or_else(|| match enc {
                VideoEncoder::H264Nvenc => "p5".to_string(),
                VideoEncoder::Libx264 => "medium".to_string(),
            });
            let aa_config = match aa {
                AaArg::Area => AaConfig::Area,
                AaArg::Msaa8 => AaConfig::Msaa8,
                AaArg::Msaa16 => AaConfig::Msaa16,
            };

            let cfg = RenderConfig {
                out_mp4: out.clone(),
                png_dir: png_dir.clone(),
                png_frames: frames,
                audio_path: audio,
                cache_dir,
                encoder: enc,
                preset: resolved_preset,
                cq,
                aa_config,
            };

            let report = render_input(&loaded, &cfg)?;

            println!("vello-motion render complete");
            println!(
                "  gpu: {} ({})",
                report.adapter_name, report.adapter_backend
            );
            println!(
                "  canvas: {}x{} @ {} fps ({} frames rendered)",
                report.width, report.height, report.fps, report.frames_rendered
            );
            println!(
                "  timing: init={:.3}s | render+encode={:.3}s ({:.2} fps, {:.2} ms/frame) | total={:.3}s ({:.2} fps)",
                report.init_time.as_secs_f64(),
                report.render_time.as_secs_f64(),
                report.effective_fps(),
                (report.render_time.as_secs_f64() * 1000.0) / (report.frames_rendered.max(1) as f64),
                report.total_time.as_secs_f64(),
                report.total_fps(),
            );
            println!(
                "  caches: static_backdrops={} hits/{} misses | cowrie_scene_cache={} hits/{} misses",
                report.backdrop_cache_hits,
                report.backdrop_cache_misses,
                report.scene_cache_hits,
                report.scene_cache_misses,
            );
            if let Some(cid) = &report.bundle_cid {
                println!("  cid:    {cid}");
            }
            if let Some((mean_db, peak_db)) = report.audio_mixed_db {
                println!("  audio:  Rust 48kHz stereo mix (mean={mean_db:.1} dB, peak={peak_db:.1} dB)");
            }
            if let Some(p) = out {
                println!("  mp4:    {}", p.display());
            }
            if let Some(d) = png_dir {
                println!("  pngs:   {} files in {}", report.pngs_written, d.display());
            }
        }
        Commands::Validate { ir } => {
            let loaded = load_input_ir(&ir)?;
            let mut asset_lib = loaded.build_asset_library();
            match loaded {
                LoadedInput::Scene {
                    ir: scene_ir,
                    cid_hex,
                    trust,
                    assets,
                    ..
                } => {
                    if let Some(ref g) = scene_ir.grade {
                        let _ = validate_grade_and_lut(g, &asset_lib)?;
                    }
                    if let Some(ref c) = scene_ir.cinema
                        && let Some(ref g) = c.post_fx.grade
                    {
                        let _ = validate_grade_and_lut(g, &asset_lib)?;
                    }
                    if let Some(ref sh) = scene_ir.shader {
                        let src = resolve_shader_source(sh, &asset_lib)?;
                        let _ = transpile_glsl_to_wgsl(&src, sh.y_flip)?;
                    }
                    let mut fonts = FontLibrary::new(scene_ir.fonts.clone());
                    let boxes = compute_scene_layout_with_assets(
                        &scene_ir,
                        &mut fonts,
                        Some(&mut asset_lib),
                        0.0,
                    )?;
                    println!("vello-motion validate OK (scene)");
                    println!(
                        "  canvas: {}x{} @ {} fps, {} frames ({:.2}s)",
                        scene_ir.canvas.width,
                        scene_ir.canvas.height,
                        scene_ir.canvas.fps,
                        scene_ir.canvas.duration_frames,
                        scene_ir.canvas.duration_frames as f64 / scene_ir.canvas.fps as f64
                    );
                    println!(
                        "  backdrops: {} | laid-out nodes: {} | embedded assets: {}",
                        scene_ir.backdrops.len(),
                        boxes.len(),
                        assets.len()
                    );
                    if let Some(cid) = cid_hex {
                        println!("  cowrie_cid: {cid}");
                    }
                    if let Some(t) = trust {
                        println!("  trust:      {} (tainted={})", t.authority_label(), t.is_tainted());
                    }
                }
                LoadedInput::Film {
                    ir: film_ir,
                    cid_hex,
                    trust,
                    assets,
                    ..
                } => {
                    let compiled = CompiledFilmTimeline::compile(&film_ir)?;
                    if let Some(ref g) = film_ir.grade {
                        let _ = validate_grade_and_lut(g, &asset_lib)?;
                    }
                    let mut total_nodes = 0usize;
                    for entry in &film_ir.scenes {
                        if let Some(ref g) = entry.scene.grade {
                            let _ = validate_grade_and_lut(g, &asset_lib)?;
                        }
                        if let Some(ref c) = entry.scene.cinema
                            && let Some(ref g) = c.post_fx.grade
                        {
                            let _ = validate_grade_and_lut(g, &asset_lib)?;
                        }
                        if let Some(ref sh) = entry.scene.shader {
                            let src = resolve_shader_source(sh, &asset_lib)?;
                            let _ = transpile_glsl_to_wgsl(&src, sh.y_flip)?;
                        }
                        let mut fonts = FontLibrary::new(entry.scene.fonts.clone());
                        total_nodes += compute_scene_layout_with_assets(
                            &entry.scene,
                            &mut fonts,
                            Some(&mut asset_lib),
                            0.0,
                        )?
                        .len();
                    }
                    println!("vello-motion validate OK (film)");
                    println!(
                        "  canvas: {}x{} @ {} fps, {} scenes, {} total frames ({:.2}s)",
                        compiled.width,
                        compiled.height,
                        compiled.fps,
                        compiled.spans.len(),
                        compiled.total_frames,
                        compiled.total_duration_sec(),
                    );
                    for sp in &compiled.spans {
                        println!(
                            "    - {:20} [{:4}..{:4}) ({}f, overlap={}, {:?})",
                            sp.id, sp.start_frame, sp.end_frame, sp.duration_frames, sp.overlap_prev_frames, sp.transition
                        );
                    }
                    println!("  laid-out nodes: {total_nodes} | embedded assets: {}", assets.len());
                    if let Some(cid) = cid_hex {
                        println!("  cowrie_cid: {cid}");
                    }
                    if let Some(t) = trust {
                        println!("  trust:      {} (tainted={})", t.authority_label(), t.is_tainted());
                    }
                }
            }
        }
        Commands::Storyboard {
            ir,
            out_dir,
            title,
            preview_width,
            frames_per_scene,
            sheet,
            html,
            apply_direction,
            out_ir,
            drop_cut,
            aa,
        } => {
            let loaded = load_input_ir(&ir)?;
            let mut assets = loaded.build_asset_library();
            let mut film = match &loaded {
                LoadedInput::Film { ir: f, .. } => f.clone(),
                LoadedInput::Scene { ir: s, .. } => wrap_scene_as_film(s),
            };

            if let Some(dir_path) = &apply_direction {
                let overrides = load_direction_overrides(dir_path)?;
                film = apply_direction_to_film(&film, &overrides, drop_cut);
                if let Some(out_ir_path) = &out_ir {
                    if let Some(parent) = out_ir_path.parent()
                        && !parent.as_os_str().is_empty()
                    {
                        std::fs::create_dir_all(parent)?;
                    }
                    std::fs::write(out_ir_path, serde_json::to_string_pretty(&film)?)?;
                    println!("vello-motion direction applied -> {}", out_ir_path.display());
                }
            }

            let resolved_title = title.unwrap_or_else(|| {
                ir.file_stem()
                    .and_then(|s| s.to_str())
                    .unwrap_or("Video Cortex Film")
                    .replace('_', " ")
            });
            let aa_config = match aa {
                AaArg::Area => AaConfig::Area,
                AaArg::Msaa8 => AaConfig::Msaa8,
                AaArg::Msaa16 => AaConfig::Msaa16,
            };
            let cfg = StoryboardConfig {
                title: resolved_title,
                out_dir,
                preview_width,
                frames_per_scene,
                sheet_path: sheet,
                html_path: html,
                aa_config,
            };
            let report = generate_storyboard(&film, &mut assets, &cfg)?;
            println!("video-cortex storyboard complete");
            println!(
                "  scenes: {} | keyframes: {} | gpu_preview: {} ms",
                report.scenes_count, report.keyframes_rendered, report.elapsed_ms
            );
            println!("  html:   {}", report.html_path.display());
            println!("  sheet:  {}", report.sheet_path.display());
            println!("  json:   {}", report.manifest_path.display());
        }
        Commands::Catalog {
            json,
            category,
            search,
        } => {
            let cat = build_engine_catalog();
            if json {
                println!("{}", serde_json::to_string_pretty(&cat)?);
            } else {
                print!(
                    "{}",
                    format_catalog_human(&cat, category.as_deref(), search.as_deref())
                );
            }
        }
        Commands::PreviewLooks {
            ir,
            image,
            out,
            scene_index,
            frame,
            looks,
            tile_width,
            aa,
        } => {
            let aa_config = match aa {
                AaArg::Area => AaConfig::Area,
                AaArg::Msaa8 => AaConfig::Msaa8,
                AaArg::Msaa16 => AaConfig::Msaa16,
            };
            let (count, sw, sh, label) = if let Some(img_path) = &image {
                let (c, w, h) = render_look_specimen_from_image(
                    img_path,
                    looks.as_deref(),
                    tile_width,
                    &out,
                    aa_config,
                )?;
                (c, w, h, format!("image={}", img_path.display()))
            } else if let Some(ir_path) = &ir {
                let loaded = load_input_ir(ir_path)?;
                let mut assets = loaded.build_asset_library();
                let scene = match &loaded {
                    LoadedInput::Scene { ir: s, .. } => s,
                    LoadedInput::Film { ir: f, .. } => pick_film_scene_for_preview(f, scene_index)?,
                };
                let hero_f = frame.unwrap_or_else(|| scene.canvas.duration_frames / 2);
                let (c, w, h) = render_look_specimen_sheet(
                    scene,
                    &mut assets,
                    hero_f,
                    looks.as_deref(),
                    tile_width,
                    &out,
                    aa_config,
                )?;
                (c, w, h, format!("frame={hero_f}"))
            } else {
                bail!("Specify either `--ir <scene.json>` or `--image <photo.png>` for preview-looks");
            };
            println!("video-cortex preview-looks complete");
            println!("  looks:  {count} tiles | {label} | sheet: {sw}x{sh}");
            println!("  output: {}", out.display());
        }
        Commands::Mcp => {
            run_mcp_stdio()?;
        }
        Commands::Studio {
            project_dir,
            ir,
            host,
            port,
            title,
        } => {
            let mut candidates: Vec<PathBuf> = Vec::new();
            if let Ok(env_dir) = std::env::var("VIDEO_CORTEX_PLUGIN_DIR") {
                candidates.push(PathBuf::from(env_dir).join("tools/studio_server.py"));
            }
            candidates.push(PathBuf::from("/home/omen/video-cortex/plugin/tools/studio_server.py"));
            candidates.push(PathBuf::from("plugin/tools/studio_server.py"));
            let script = candidates
                .into_iter()
                .find(|p| p.is_file())
                .ok_or_else(|| {
                    anyhow::anyhow!(
                        "Could not locate plugin/tools/studio_server.py (set VIDEO_CORTEX_PLUGIN_DIR)"
                    )
                })?;
            let exe = std::env::current_exe().unwrap_or_else(|_| PathBuf::from("video-cortex"));
            let mut cmd = std::process::Command::new("python3");
            cmd.arg(&script)
                .arg("--project-dir")
                .arg(&project_dir)
                .arg("--host")
                .arg(&host)
                .arg("--port")
                .arg(port.to_string())
                .arg("--bin")
                .arg(&exe);
            if let Some(ir_p) = &ir {
                cmd.arg("--ir").arg(ir_p);
            }
            if let Some(t) = &title {
                cmd.arg("--title").arg(t);
            }
            let status = cmd.status()?;
            if !status.success() {
                bail!("video-cortex studio exited with status {:?}", status.code());
            }
        }
        Commands::New {
            out_dir,
            title,
            aspect,
            fps,
        } => {
            let rep = scaffold_project(&ScaffoldConfig {
                out_dir,
                title,
                aspect,
                fps,
            })?;
            println!("video-cortex new complete");
            println!("  project: {}", rep.project_dir.display());
            println!("  files:   {}", rep.created_files.len());
            for f in &rep.created_files {
                println!("    - {}", f.display());
            }
        }
        Commands::Captions {
            ir,
            timeline,
            out,
            style,
            max_words,
            font_size,
        } => {
            let loaded = load_input_ir(&ir)?;
            let mut film = match loaded {
                LoadedInput::Film { ir: f, .. } => f,
                LoadedInput::Scene { ir: s, .. } => wrap_scene_as_film(&s),
            };
            let tl_text = std::fs::read_to_string(&timeline)?;
            let mut cfg = CaptionConfig::default();
            cfg.style = CaptionStyle::from_str_loose(&style).ok_or_else(|| {
                anyhow::anyhow!(
                    "Unknown caption style `{style}` (expected editorial_karaoke, minimal_subtitle, cinema_lower_third)"
                )
            })?;
            cfg.max_words_per_chunk = max_words.clamp(1, 12);
            if let Some(fs) = font_size {
                cfg.font_size = fs;
            }
            let injected = apply_word_captions_to_film(&mut film, &tl_text, &cfg)?;
            if let Some(parent) = out.parent()
                && !parent.as_os_str().is_empty()
            {
                std::fs::create_dir_all(parent)?;
            }
            std::fs::write(&out, serde_json::to_string_pretty(&film)? + "\n")?;
            println!("video-cortex captions complete");
            println!("  style:   {} | chunks: {}", cfg.style.as_str(), injected);
            println!("  output:  {}", out.display());
        }
        Commands::Shader { command } => match command {
            ShaderCommands::List {
                collection,
                search,
                dialect,
                limit,
                json,
            } => {
                let script = find_plugin_tool("shader_gallery.py")?;
                let mut cmd = std::process::Command::new("python3");
                cmd.arg(&script)
                    .arg("search")
                    .arg(search.as_deref().unwrap_or(""))
                    .arg("--limit")
                    .arg(limit.to_string());
                if let Some(c) = &collection {
                    cmd.arg("--collection").arg(c);
                }
                if let Some(d) = &dialect {
                    cmd.arg("--dialect").arg(d);
                }
                if json {
                    cmd.arg("--json");
                }
                let status = cmd.status()?;
                if !status.success() {
                    bail!("video-cortex shader list exited with status {:?}", status.code());
                }
            }
            ShaderCommands::Inspect { target, json } => {
                let cfg = shader_config_from_target(&target);
                let assets = AssetLibrary::new(Default::default(), None, true);
                let source = resolve_shader_source(&cfg, &assets)?;
                let compiled = transpile_glsl_to_wgsl(&source, cfg.y_flip)?;
                if json {
                    let payload = serde_json::json!({
                        "ok": true,
                        "target": target,
                        "resolved_src": cfg.src,
                        "dialect": compiled.dialect,
                        "uses_channels": compiled.uses_channels,
                        "lines": source.lines().count(),
                        "uniforms": compiled.uniforms,
                        "wgsl_bytes": compiled.wgsl.len(),
                    });
                    println!("{}", serde_json::to_string_pretty(&payload)?);
                } else {
                    println!("video-cortex shader inspect OK");
                    println!("  src:      {}", cfg.src);
                    println!("  dialect:  {:?}", compiled.dialect);
                    println!("  lines:    {} | wgsl: {} B | channels: {}", source.lines().count(), compiled.wgsl.len(), compiled.uses_channels);
                    if compiled.uniforms.is_empty() {
                        println!("  uniforms: (built-ins only)");
                    } else {
                        println!("  uniforms ({}):", compiled.uniforms.len());
                        for u in &compiled.uniforms {
                            println!("    - {:20} {:?} (slot={}, comp={}, default={})", u.name, u.ty, u.slot, u.component, u.default_val);
                        }
                    }
                }
            }
            ShaderCommands::Validate { target, json } => {
                let cfg = shader_config_from_target(&target);
                let assets = AssetLibrary::new(Default::default(), None, true);
                let source = resolve_shader_source(&cfg, &assets)?;
                let compiled = transpile_glsl_to_wgsl(&source, cfg.y_flip)?;
                if json {
                    let payload = serde_json::json!({
                        "ok": true,
                        "target": target,
                        "dialect": compiled.dialect,
                        "uniforms": compiled.uniforms,
                        "uses_channels": compiled.uses_channels,
                        "wgsl_bytes": compiled.wgsl.len(),
                    });
                    println!("{}", serde_json::to_string_pretty(&payload)?);
                } else {
                    println!("video-cortex shader validate OK (Naga 30 -> WGSL)");
                    println!(
                        "  src: {} | dialect: {:?} | uniforms: {} | wgsl: {} B",
                        cfg.src,
                        compiled.dialect,
                        compiled.uniforms.len(),
                        compiled.wgsl.len()
                    );
                }
            }
            ShaderCommands::Preview {
                input,
                out,
                time,
                width,
                height,
                look,
                uniforms,
                no_y_flip,
                json,
            } => {
                let mut cfg = shader_config_from_target(&input);
                cfg.y_flip = !no_y_flip;
                for raw in &uniforms {
                    let (k, v) = parse_uniform_arg(raw)?;
                    cfg.uniforms.insert(k, AnimValue::Constant(v));
                }
                let grade = look.as_ref().and_then(|l| {
                    let t = l.trim();
                    if t.is_empty() || t.eq_ignore_ascii_case("none") {
                        None
                    } else {
                        Some(CinemaGradeConfig {
                            look: Some(t.to_string()),
                            ..CinemaGradeConfig::default()
                        })
                    }
                });
                let mut assets = AssetLibrary::new(Default::default(), None, true);
                let report = render_shader_still_png(
                    &cfg,
                    width.clamp(64, 3840),
                    height.clamp(64, 3840),
                    time,
                    grade.as_ref(),
                    &mut assets,
                    &out,
                )?;
                if json {
                    println!("{}", serde_json::to_string_pretty(&report)?);
                } else {
                    println!("video-cortex shader preview OK");
                    println!("  gpu:     {} ({})", report.adapter_name, report.adapter_backend);
                    println!(
                        "  shader:  {} ({:?}, {}x{} @ t={:.2}s)",
                        cfg.src, report.dialect, report.width, report.height, report.time_sec
                    );
                    println!(
                        "  timing:  compile={:.1} ms | gpu_render={:.1} ms | total={:.1} ms",
                        report.compile_ms, report.render_ms, report.total_ms
                    );
                    println!("  output:  {}", report.out_png.display());
                }
            }
            ShaderCommands::Bundle { input, out, json } => {
                let script = find_plugin_tool("shader_gallery.py")?;
                let mut cmd = std::process::Command::new("python3");
                cmd.arg(&script)
                    .arg("bundle")
                    .arg(&input)
                    .arg("-o")
                    .arg(&out);
                if json {
                    cmd.arg("--json");
                }
                let status = cmd.status()?;
                if !status.success() {
                    bail!("video-cortex shader bundle exited with status {:?}", status.code());
                }
            }
        },
        Commands::Info => {
            let gpu = HeadlessGpu::new(256, 256, AaConfig::Area)?;
            println!("vello-motion headless GPU probe OK");
            println!("  adapter: {}", gpu.adapter_name);
            println!("  backend: {}", gpu.adapter_backend);
            println!("  display: none (100% headless)");
        }
    }

    Ok(())
}
