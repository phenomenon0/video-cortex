use anyhow::{Result, bail};
use clap::{Parser, Subcommand, ValueEnum};
use std::path::PathBuf;
use vello::AaConfig;
use vello_motion::cowrie_bundle::BundleTrust;
use vello_motion::fonts::FontLibrary;
use vello_motion::gpu::HeadlessGpu;
use vello_motion::layout::compute_scene_layout;
use vello_motion::output::VideoEncoder;
use vello_motion::timeline::CompiledFilmTimeline;
use vello_motion::{
    LoadedInput, RenderConfig, compile_ir_file_to_cowrie, load_input_ir, render_input,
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

    /// Probe headless Vulkan GPU adapter without opening any window.
    Info,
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
            match loaded {
                LoadedInput::Scene {
                    ir: scene_ir,
                    cid_hex,
                    trust,
                    assets,
                    ..
                } => {
                    let mut fonts = FontLibrary::new(scene_ir.fonts.clone());
                    let boxes = compute_scene_layout(&scene_ir, &mut fonts, 0.0)?;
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
                    let mut total_nodes = 0usize;
                    for entry in &film_ir.scenes {
                        let mut fonts = FontLibrary::new(entry.scene.fonts.clone());
                        total_nodes += compute_scene_layout(&entry.scene, &mut fonts, 0.0)?.len();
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
