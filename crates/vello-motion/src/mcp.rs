//! Native Zero-Dependency Stdio MCP (Model Context Protocol, JSON-RPC 2.0) Server.
//!
//! Exposes 16 coarse, high-leverage Video Cortex studio tools directly in any MCP-capable
//! agent's tool schema (`video-cortex mcp`) — eliminating blind CLI flag guessing while
//! staying lightweight, self-describing, and 100% backed by the canonical Rust engine.

use crate::assets::AssetLibrary;
use crate::captions::{CaptionConfig, CaptionStyle, apply_word_captions_to_film};
use crate::catalog::{
    build_engine_catalog, pick_film_scene_for_preview, render_look_specimen_from_image,
    render_look_specimen_sheet,
};
use crate::fonts::FontLibrary;
use crate::grade::{CinemaGradeConfig, validate_grade_and_lut};
use crate::ir::AnimValue;
use crate::layout::compute_scene_layout_with_assets;
use crate::output::VideoEncoder;
use crate::scaffold::{ScaffoldConfig, scaffold_project};
use crate::shader_fx::{
    ShaderLayerConfig, resolve_shader_source, transpile_glsl_to_wgsl,
};
use crate::storyboard::{
    StoryboardConfig, apply_direction_to_film, generate_storyboard, load_direction_overrides,
    wrap_scene_as_film,
};
use crate::timeline::CompiledFilmTimeline;
use crate::{
    LoadedInput, RenderConfig, load_input_ir, render_input, render_shader_still_png,
};
use anyhow::{Context, Result, bail};
use serde_json::{Value, json};
use std::io::{self, BufRead, Write};
use std::path::{Path, PathBuf};
use std::process::Command;
use vello::AaConfig;

const PROTOCOL_VERSION: &str = "2024-11-05";

fn plugin_tools_dir() -> PathBuf {
    if let Ok(env_dir) = std::env::var("VIDEO_CORTEX_PLUGIN_DIR") {
        let p = PathBuf::from(env_dir).join("tools");
        if p.is_dir() {
            return p;
        }
    }
    let home_repo = PathBuf::from("/home/omen/video-cortex/plugin/tools");
    if home_repo.is_dir() {
        return home_repo;
    }
    PathBuf::from("plugin/tools")
}

fn tool_definitions() -> Value {
    json!([
        {
            "name": "vc_catalog",
            "description": "Discover EVERY Video Cortex capability: 16 Vizvim/AgX cinema looks, 11 photochemical film stocks, 4 film gauges, 4 tone mappers, 5 NTSC video formats, 4 editorial Codex styles, 21 GPU video transitions, 7 cinema audio transition DSP modes, and 16 modal Foley SFX. Always call this before writing FilmIr or choosing looks/transitions.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "category": { "type": "string", "description": "Optional filter: all, looks, transitions, audio, stocks, gauges, tone_mappers, video_formats, editorial, mattes, sfx" },
                    "search": { "type": "string", "description": "Optional keyword filter across IDs, descriptions, and mood tags" }
                }
            }
        },
        {
            "name": "vc_curate_moodboard",
            "description": "Stage 1 Pre-Production Moodboard Curator: searches normal art/photo galleries (Openverse, DeviantArt concept art, ArtStation RSS, Pinterest public boards, Art Institute, Cleveland Art, Wikimedia, Internet Archive, plus Unsplash/Pexels/TMDB when API keys are set) and YouTube/Vimeo reference videos into 4 buckets (Style & World, Character Design, Set Design, Reference Videos/Movies), extracts a 5-color palette, renders GPU Vizvim Look Specimens directly onto the hero reference photo, and builds an interactive Notion-calm Moodboard HTML + moodboard_sheet.png + moodboard.json.",
            "inputSchema": {
                "type": "object",
                "required": ["title", "out_dir"],
                "properties": {
                    "title": { "type": "string", "description": "Project / film title" },
                    "out_dir": { "type": "string", "description": "Output directory for moodboard index.html, moodboard_sheet.png, look_specimens.png, moodboard.json" },
                    "style_query": { "type": "string", "description": "Query for Style & World lighting, color, and atmosphere references" },
                    "character_query": { "type": "string", "description": "Optional query for Character Design, wardrobe, and casting references" },
                    "set_query": { "type": "string", "description": "Optional query for Set, Architecture, and Prop Design references" },
                    "movie_query": { "type": "string", "description": "Optional reference movie cinematography search (uses TMDB if TMDB_API_KEY set)" },
                    "pinterest_boards": { "type": "array", "items": { "type": "string" }, "description": "Public Pinterest board URLs or <user>/<board>" },
                    "ref_urls": { "type": "array", "items": { "type": "string" }, "description": "Direct gallery/website/still URLs pinned via OpenGraph" },
                    "video_urls": { "type": "array", "items": { "type": "string" }, "description": "YouTube or Vimeo reference video/trailer URLs" },
                    "sources": { "type": "string", "description": "Optional comma-separated sources (default: openverse,deviantart,artstation,cleveland,artic,wikimedia)" },
                    "limit": { "type": "integer", "description": "Max items per source per query (default 3)" }
                }
            }
        },
        {
            "name": "vc_preview_looks",
            "description": "Render a real Vulkan GPU Look Specimen Contact Sheet PNG comparing Vizvim photochemical film stocks & AgX/OpenDRT looks directly on EITHER a raw reference photo (`image_path`) OR a Scene/Film IR (`ir_path`).",
            "inputSchema": {
                "type": "object",
                "required": ["out_png"],
                "properties": {
                    "image_path": { "type": "string", "description": "Path to a raw PNG/JPG/WebP reference photo (for Moodboard look auditioning)" },
                    "ir_path": { "type": "string", "description": "Path to a Scene/Film JSON or .cowrie IR" },
                    "out_png": { "type": "string", "description": "Output PNG contact sheet path" },
                    "looks": { "type": "array", "items": { "type": "string" }, "description": "Optional subset of look IDs (defaults to original + all 16 looks)" },
                    "scene_index": { "type": "integer", "description": "0-based scene index when using ir_path" },
                    "frame": { "type": "integer", "description": "Local frame index when using ir_path" },
                    "tile_width": { "type": "integer", "description": "Tile width in pixels (default 280)" }
                }
            }
        },
        {
            "name": "vc_archive_search",
            "description": "Parallel search for broadcast-safe Public Domain / CC archival plates across Openverse, Wikimedia Commons, Art Institute, Cleveland Museum, Internet Archive, and Library of Congress (7s non-blocking timeout).",
            "inputSchema": {
                "type": "object",
                "required": ["query"],
                "properties": {
                    "query": { "type": "string" },
                    "sources": { "type": "string", "description": "Comma-separated sources (default: openverse,wikimedia,artic,cleveland,ia)" },
                    "limit": { "type": "integer", "description": "Max results per source (default 5)" }
                }
            }
        },
        {
            "name": "vc_archive_fetch",
            "description": "Download a verified archival plate, write attribution credit metadata, and optionally create an alpha cutout with honest removed-pixel coverage reporting.",
            "inputSchema": {
                "type": "object",
                "required": ["url", "out_path"],
                "properties": {
                    "url": { "type": "string" },
                    "out_path": { "type": "string" },
                    "title": { "type": "string" },
                    "source_url": { "type": "string" },
                    "license": { "type": "string" },
                    "creator": { "type": "string" },
                    "cutout": { "type": "boolean" },
                    "manifest_path": { "type": "string" }
                }
            }
        },
        {
            "name": "vc_validate",
            "description": "Strict fail-fast CPU validation of a Scene/Film JSON or .cowrie IR: verifies schema, all Look presets, FilmStock/Transition enums, .cube 3D LUT file existence & parsing, fonts, and layout.",
            "inputSchema": {
                "type": "object",
                "required": ["ir_path"],
                "properties": {
                    "ir_path": { "type": "string" }
                }
            }
        },
        {
            "name": "vc_storyboard",
            "description": "Generate fast GPU-rendered Visual Storyboard previews (Entry/Hero/Exit keyframes, storyboard_sheet.png, interactive Notion-calm index.html with Look/Transition/Audio DSP controls, and storyboard.json), optionally applying exported direction.json.",
            "inputSchema": {
                "type": "object",
                "required": ["ir_path", "out_dir"],
                "properties": {
                    "ir_path": { "type": "string" },
                    "out_dir": { "type": "string" },
                    "title": { "type": "string" },
                    "preview_width": { "type": "integer", "description": "Preview width in px (default 480)" },
                    "frames_per_scene": { "type": "integer", "description": "1..3 keyframes per scene (default 3)" },
                    "apply_direction": { "type": "string", "description": "Optional direction.json path to apply before rendering previews" },
                    "out_ir": { "type": "string", "description": "Optional output path for the directed FilmIr JSON" },
                    "drop_cut": { "type": "boolean" }
                }
            }
        },
        {
            "name": "vc_render",
            "description": "Headless Vulkan GPU render of a Scene/Film JSON or .cowrie IR to 1-pass NVENC/x264 MP4 with 3D PBR, Vizvim Film/AgX grading, 21 GPU transitions, and native Rust 48kHz stereo audio mixing.",
            "inputSchema": {
                "type": "object",
                "required": ["ir_path", "out_mp4"],
                "properties": {
                    "ir_path": { "type": "string" },
                    "out_mp4": { "type": "string" },
                    "audio_path": { "type": "string" },
                    "cache_dir": { "type": "string" },
                    "encoder": { "type": "string", "enum": ["nvenc", "libx264"] },
                    "cq": { "type": "integer" }
                }
            }
        },
        {
            "name": "vc_qa",
            "description": "Run broadcast QA on a rendered MP4 (decode verification, loudness mean/peak dB, blank-frame detection, and QA contact sheet PNG).",
            "inputSchema": {
                "type": "object",
                "required": ["mp4_path"],
                "properties": {
                    "mp4_path": { "type": "string" },
                    "sheet_png": { "type": "string" }
                }
            }
        },
        {
            "name": "vc_voice_cast",
            "description": "Synthesize multi-character Fish Audio S2 Pro neural voiceover in a single-load pure-CUDA batch pass (or timed placeholder stems for early prototyping), returning voice_tracks.json and RMS-aligned timeline.json for FilmIr audio_map and wordFrame() anchoring.",
            "inputSchema": {
                "type": "object",
                "required": ["script_path", "out_dir"],
                "properties": {
                    "script_path": { "type": "string", "description": "Path to cast script JSON (cast + lines with optional Fish S2 [prosody] tags)" },
                    "out_dir": { "type": "string", "description": "Output directory for WAV clips, voice_tracks.json, timeline.json" },
                    "model_dir": { "type": "string", "description": "Optional Fish S2 Pro weights directory (auto-detects FISH_S2_MODEL_DIR)" },
                    "placeholder": { "type": "boolean", "description": "Use fast synthetic timing stems instead of GPU weights" },
                    "dry_run": { "type": "boolean", "description": "Estimate timeline only without writing WAV files" },
                    "seed": { "type": "integer", "description": "Base PRNG seed (default 1963)" }
                }
            }
        },
        {
            "name": "vc_new_project",
            "description": "Bootstrap a complete ready-to-direct Video Cortex film workspace (cast_script.json, film.jsx, film.json with 4x MSAA PBR + HDRI + SSAO + Kodak 500T, assets/, moodboard/, storyboard/, README.md).",
            "inputSchema": {
                "type": "object",
                "required": ["out_dir", "title"],
                "properties": {
                    "out_dir": { "type": "string", "description": "Directory to scaffold the new project into" },
                    "title": { "type": "string", "description": "Film / project title" },
                    "aspect": { "type": "string", "enum": ["9:16", "16:9", "1:1"], "description": "Canvas aspect ratio (default 9:16)" },
                    "fps": { "type": "integer", "description": "Frame rate (default 30)" }
                }
            }
        },
        {
            "name": "vc_captions",
            "description": "Burn animated word-synced documentary captions (editorial_karaoke, minimal_subtitle, or cinema_lower_third) from timeline.json directly into a FilmIr JSON.",
            "inputSchema": {
                "type": "object",
                "required": ["ir_path", "timeline_path", "out_ir"],
                "properties": {
                    "ir_path": { "type": "string", "description": "Input FilmIr JSON or .cowrie path" },
                    "timeline_path": { "type": "string", "description": "Path to voice_cast.py / Whisper timeline.json" },
                    "out_ir": { "type": "string", "description": "Output captioned FilmIr JSON path" },
                    "style": { "type": "string", "enum": ["editorial_karaoke", "minimal_subtitle", "cinema_lower_third"] },
                    "max_words": { "type": "integer", "description": "Max words per caption chunk (default 4)" },
                    "font_size": { "type": "number", "description": "Optional font size override in pixels" }
                }
            }
        },
        {
            "name": "vc_browser_source",
            "description": "Source visual references, JS-rendered gallery images, and clean editorial research via Lolaplex/agents-browser (zero-Node headless Chrome CDP; never bypasses CAPTCHAs or login walls).",
            "inputSchema": {
                "type": "object",
                "required": ["action"],
                "properties": {
                    "action": { "type": "string", "enum": ["doctor", "search", "scrape-gallery", "read-url"] },
                    "query": { "type": "string", "description": "Search query (when action='search')" },
                    "url": { "type": "string", "description": "Target gallery or article URL (when action='scrape-gallery' or 'read-url')" },
                    "limit": { "type": "integer", "description": "Max image/page results (default 6)" }
                }
            }
        },
        {
            "name": "vc_shader_search",
            "description": "Search, list collections, or inspect source + uniforms from the 1,001-study GLSL Reference Library (`shaders/gallery/`). Inspo-First, Bespoke-by-Default: study lighting, SDF, material, and motion recipes here to author custom scene shaders tailored to the film (attach a gallery `shader://` verbatim only when it is an exact match).",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "action": { "type": "string", "enum": ["search", "collections", "inspect"], "description": "Operation (default 'search')" },
                    "query": { "type": "string", "description": "Keyword search across titles, tags, collections, and uniforms" },
                    "collection": { "type": "string", "description": "Optional collection slug (e.g. mechanical, fluids, urban, showcases)" },
                    "dialect": { "type": "string", "enum": ["glsl_study", "shadertoy", "wgsl"] },
                    "shader_id": { "type": "string", "description": "Required when action='inspect' (e.g. mechanical/02_involute_gear_pair)" },
                    "limit": { "type": "integer", "description": "Max search results (default 20)" }
                }
            }
        },
        {
            "name": "vc_shader_validate",
            "description": "Compile and validate GLSL ES 3.00, Shadertoy (`mainImage`), or WGSL fragment shader source through Video Cortex's pure-Rust Naga 30 -> WGSL compiler (CPU-only, zero Chromium), returning reflected custom uniforms or exact compiler diagnostics.",
            "inputSchema": {
                "type": "object",
                "properties": {
                    "src": { "type": "string", "description": "Gallery URI (`shader://<collection>/<slug>`) or local `.glsl`/`.wgsl` path" },
                    "inline": { "type": "string", "description": "Inline GLSL ES 3.00 / Shadertoy / WGSL source code (overrides `src`)" },
                    "y_flip": { "type": "boolean", "description": "Flip gl_FragCoord.y to WebGL2/Shadertoy bottom-left convention (default true)" }
                }
            }
        },
        {
            "name": "vc_shader_preview",
            "description": "Render a live headless Vulkan GPU preview PNG of a bespoke or gallery GLSL/Shadertoy/WGSL shader with optional Vizvim film look grading and custom uniform overrides.",
            "inputSchema": {
                "type": "object",
                "required": ["out_png"],
                "properties": {
                    "src": { "type": "string", "description": "Gallery URI (`shader://<collection>/<slug>`) or local `.glsl`/`.wgsl` path" },
                    "inline": { "type": "string", "description": "Inline GLSL ES 3.00 / Shadertoy / WGSL source code (overrides `src`)" },
                    "out_png": { "type": "string", "description": "Output PNG still path" },
                    "time": { "type": "number", "description": "Time in seconds (default 1.2)" },
                    "width": { "type": "integer", "description": "Preview width in px (default 640)" },
                    "height": { "type": "integer", "description": "Preview height in px (default 480)" },
                    "look": { "type": "string", "description": "Optional Vizvim look preset (e.g. kodak_500t, barry_lyndon, noir_35mm)" },
                    "uniforms": { "type": "object", "description": "Optional map of custom uniform name -> numeric/boolean value" },
                    "y_flip": { "type": "boolean", "description": "Flip gl_FragCoord.y (default true)" }
                }
            }
        }
    ])
}

fn run_python_tool(script_name: &str, args: &[String]) -> Result<String> {
    let script = plugin_tools_dir().join(script_name);
    if !script.exists() {
        bail!("Plugin tool script not found at {}", script.display());
    }
    let out = Command::new("python3")
        .arg(&script)
        .args(args)
        .output()
        .with_context(|| format!("Failed executing python3 {}", script.display()))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        let stdout = String::from_utf8_lossy(&out.stdout);
        bail!("{} failed (exit {:?}):\n{}\n{}", script_name, out.status.code(), stderr.trim(), stdout.trim());
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn handle_tool_call(name: &str, args: &Value) -> Result<Value> {
    match name {
        "vc_catalog" => {
            let cat = build_engine_catalog();
            let category = args.get("category").and_then(|v| v.as_str());
            let search = args.get("search").and_then(|v| v.as_str());
            if category.is_none() && search.is_none() {
                Ok(serde_json::to_value(&cat)?)
            } else {
                Ok(json!({
                    "filtered_summary": crate::catalog::format_catalog_human(&cat, category, search),
                    "full_counts": {
                        "looks": cat.looks.len(),
                        "film_stocks": cat.film_stocks.len(),
                        "transitions": cat.transitions.len(),
                        "audio_transitions": cat.audio_transitions.len(),
                        "sfx": cat.sfx.len()
                    }
                }))
            }
        }
        "vc_curate_moodboard" => {
            let title = args.get("title").and_then(|v| v.as_str()).context("Missing `title`")?;
            let out_dir = args.get("out_dir").and_then(|v| v.as_str()).context("Missing `out_dir`")?;
            let mut cli = vec![
                "curate".to_string(),
                "--title".to_string(),
                title.to_string(),
                "--out-dir".to_string(),
                out_dir.to_string(),
            ];
            for (json_k, flag) in [
                ("style_query", "--style-query"),
                ("character_query", "--character-query"),
                ("set_query", "--set-query"),
                ("movie_query", "--movie-query"),
                ("sources", "--sources"),
            ] {
                if let Some(s) = args.get(json_k).and_then(|v| v.as_str())
                    && !s.trim().is_empty()
                {
                    cli.push(flag.to_string());
                    cli.push(s.to_string());
                }
            }
            for (json_k, flag) in [
                ("pinterest_boards", "--pinterest-board"),
                ("ref_urls", "--ref-url"),
                ("video_urls", "--video-url"),
            ] {
                if let Some(arr) = args.get(json_k).and_then(|v| v.as_array()) {
                    for v in arr {
                        if let Some(s) = v.as_str() {
                            cli.push(flag.to_string());
                            cli.push(s.to_string());
                        }
                    }
                }
            }
            if let Some(lim) = args.get("limit").and_then(|v| v.as_u64()) {
                cli.push("--limit".to_string());
                cli.push(lim.to_string());
            }
            let stdout = run_python_tool("moodboard_curate.py", &cli)?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_preview_looks" => {
            let out_png = PathBuf::from(
                args.get("out_png").and_then(|v| v.as_str()).context("Missing `out_png`")?,
            );
            let tile_w = args.get("tile_width").and_then(|v| v.as_u64()).unwrap_or(280) as u32;
            let looks: Option<Vec<String>> = args
                .get("looks")
                .and_then(|v| v.as_array())
                .map(|a| a.iter().filter_map(|x| x.as_str().map(|s| s.to_string())).collect());
            let (count, sw, sh) = if let Some(img_p) = args.get("image_path").and_then(|v| v.as_str()) {
                render_look_specimen_from_image(
                    Path::new(img_p),
                    looks.as_deref(),
                    tile_w,
                    &out_png,
                    AaConfig::Area,
                )?
            } else if let Some(ir_p) = args.get("ir_path").and_then(|v| v.as_str()) {
                let loaded = load_input_ir(Path::new(ir_p))?;
                let mut assets = loaded.build_asset_library();
                let scene_idx = args.get("scene_index").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let scene = match &loaded {
                    LoadedInput::Scene { ir, .. } => ir,
                    LoadedInput::Film { ir, .. } => pick_film_scene_for_preview(ir, scene_idx)?,
                };
                let frame = args
                    .get("frame")
                    .and_then(|v| v.as_u64())
                    .map(|f| f as u32)
                    .unwrap_or_else(|| scene.canvas.duration_frames / 2);
                render_look_specimen_sheet(
                    scene,
                    &mut assets,
                    frame,
                    looks.as_deref(),
                    tile_w,
                    &out_png,
                    AaConfig::Area,
                )?
            } else {
                bail!("Provide either `image_path` or `ir_path` for vc_preview_looks");
            };
            Ok(json!({
                "ok": true,
                "tiles": count,
                "sheet_width": sw,
                "sheet_height": sh,
                "out_png": out_png.display().to_string()
            }))
        }
        "vc_archive_search" => {
            let query = args.get("query").and_then(|v| v.as_str()).context("Missing `query`")?;
            let sources = args
                .get("sources")
                .and_then(|v| v.as_str())
                .unwrap_or("openverse,wikimedia,artic,cleveland,ia");
            let limit = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(5);
            let stdout = run_python_tool(
                "archive_fetch.py",
                &[
                    "search".to_string(),
                    query.to_string(),
                    "--sources".to_string(),
                    sources.to_string(),
                    "--limit".to_string(),
                    limit.to_string(),
                    "--json".to_string(),
                ],
            )?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_archive_fetch" => {
            let url = args.get("url").and_then(|v| v.as_str()).context("Missing `url`")?;
            let out_path = args.get("out_path").and_then(|v| v.as_str()).context("Missing `out_path`")?;
            let mut cli = vec![
                "fetch".to_string(),
                url.to_string(),
                "--out".to_string(),
                out_path.to_string(),
            ];
            for (k, f) in [
                ("title", "--title"),
                ("source_url", "--source-url"),
                ("license", "--license"),
                ("creator", "--creator"),
                ("manifest_path", "--manifest"),
            ] {
                if let Some(s) = args.get(k).and_then(|v| v.as_str()) {
                    cli.push(f.to_string());
                    cli.push(s.to_string());
                }
            }
            if args.get("cutout").and_then(|v| v.as_bool()).unwrap_or(false) {
                cli.push("--cutout".to_string());
            }
            let stdout = run_python_tool("archive_fetch.py", &cli)?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_validate" => {
            let ir_path = PathBuf::from(
                args.get("ir_path").and_then(|v| v.as_str()).context("Missing `ir_path`")?,
            );
            let loaded = load_input_ir(&ir_path)?;
            let mut assets = loaded.build_asset_library();
            match loaded {
                LoadedInput::Scene { ir, .. } => {
                    if let Some(ref g) = ir.grade {
                        validate_grade_and_lut(g, &assets)?;
                    }
                    if let Some(ref c) = ir.cinema
                        && let Some(ref g) = c.post_fx.grade
                    {
                        validate_grade_and_lut(g, &assets)?;
                    }
                    if let Some(ref sh) = ir.shader {
                        let src = resolve_shader_source(sh, &assets)?;
                        let _ = transpile_glsl_to_wgsl(&src, sh.y_flip)?;
                    }
                    let mut fonts = FontLibrary::new(ir.fonts.clone());
                    let boxes = compute_scene_layout_with_assets(&ir, &mut fonts, Some(&mut assets), 0.0)?;
                    Ok(json!({
                        "ok": true,
                        "kind": "scene",
                        "width": ir.canvas.width,
                        "height": ir.canvas.height,
                        "fps": ir.canvas.fps,
                        "duration_frames": ir.canvas.duration_frames,
                        "nodes": boxes.len()
                    }))
                }
                LoadedInput::Film { ir, .. } => {
                    let compiled = CompiledFilmTimeline::compile(&ir)?;
                    if let Some(ref g) = ir.grade {
                        validate_grade_and_lut(g, &assets)?;
                    }
                    let mut total_nodes = 0usize;
                    for entry in &ir.scenes {
                        if let Some(ref g) = entry.scene.grade {
                            validate_grade_and_lut(g, &assets)?;
                        }
                        if let Some(ref c) = entry.scene.cinema
                            && let Some(ref g) = c.post_fx.grade
                        {
                            validate_grade_and_lut(g, &assets)?;
                        }
                        if let Some(ref sh) = entry.scene.shader {
                            let src = resolve_shader_source(sh, &assets)?;
                            let _ = transpile_glsl_to_wgsl(&src, sh.y_flip)?;
                        }
                        let mut fonts = FontLibrary::new(entry.scene.fonts.clone());
                        total_nodes += compute_scene_layout_with_assets(
                            &entry.scene,
                            &mut fonts,
                            Some(&mut assets),
                            0.0,
                        )?
                        .len();
                    }
                    Ok(json!({
                        "ok": true,
                        "kind": "film",
                        "width": compiled.width,
                        "height": compiled.height,
                        "fps": compiled.fps,
                        "scenes": compiled.spans.len(),
                        "total_frames": compiled.total_frames,
                        "duration_sec": compiled.total_duration_sec(),
                        "nodes": total_nodes
                    }))
                }
            }
        }
        "vc_storyboard" => {
            let ir_path = PathBuf::from(
                args.get("ir_path").and_then(|v| v.as_str()).context("Missing `ir_path`")?,
            );
            let out_dir = PathBuf::from(
                args.get("out_dir").and_then(|v| v.as_str()).context("Missing `out_dir`")?,
            );
            let loaded = load_input_ir(&ir_path)?;
            let mut assets = loaded.build_asset_library();
            let mut film = match &loaded {
                LoadedInput::Film { ir, .. } => ir.clone(),
                LoadedInput::Scene { ir, .. } => wrap_scene_as_film(ir),
            };
            if let Some(dir_p) = args.get("apply_direction").and_then(|v| v.as_str()) {
                let ov = load_direction_overrides(Path::new(dir_p))?;
                let drop_cut = args.get("drop_cut").and_then(|v| v.as_bool()).unwrap_or(false);
                film = apply_direction_to_film(&film, &ov, drop_cut);
                if let Some(out_ir) = args.get("out_ir").and_then(|v| v.as_str()) {
                    std::fs::write(out_ir, serde_json::to_string_pretty(&film)?)?;
                }
            }
            let title = args
                .get("title")
                .and_then(|v| v.as_str())
                .unwrap_or("Video Cortex Storyboard")
                .to_string();
            let cfg = StoryboardConfig {
                title,
                out_dir,
                preview_width: args.get("preview_width").and_then(|v| v.as_u64()).unwrap_or(480) as u32,
                frames_per_scene: args.get("frames_per_scene").and_then(|v| v.as_u64()).unwrap_or(3) as usize,
                sheet_path: None,
                html_path: None,
                aa_config: AaConfig::Area,
            };
            let rep = generate_storyboard(&film, &mut assets, &cfg)?;
            Ok(json!({
                "ok": true,
                "scenes": rep.scenes_count,
                "keyframes": rep.keyframes_rendered,
                "elapsed_ms": rep.elapsed_ms,
                "html": rep.html_path.display().to_string(),
                "sheet": rep.sheet_path.display().to_string(),
                "manifest": rep.manifest_path.display().to_string()
            }))
        }
        "vc_render" => {
            let ir_path = PathBuf::from(
                args.get("ir_path").and_then(|v| v.as_str()).context("Missing `ir_path`")?,
            );
            let out_mp4 = PathBuf::from(
                args.get("out_mp4").and_then(|v| v.as_str()).context("Missing `out_mp4`")?,
            );
            let loaded = load_input_ir(&ir_path)?;
            let enc = match args.get("encoder").and_then(|v| v.as_str()).unwrap_or("nvenc") {
                "libx264" => VideoEncoder::Libx264,
                _ => VideoEncoder::H264Nvenc,
            };
            let preset = match enc {
                VideoEncoder::H264Nvenc => "p5".to_string(),
                VideoEncoder::Libx264 => "medium".to_string(),
            };
            let cfg = RenderConfig {
                out_mp4: Some(out_mp4.clone()),
                png_dir: None,
                png_frames: None,
                audio_path: args.get("audio_path").and_then(|v| v.as_str()).map(PathBuf::from),
                cache_dir: args.get("cache_dir").and_then(|v| v.as_str()).map(PathBuf::from),
                encoder: enc,
                preset,
                cq: args.get("cq").and_then(|v| v.as_u64()).unwrap_or(18) as u32,
                aa_config: AaConfig::Area,
            };
            let rep = render_input(&loaded, &cfg)?;
            Ok(json!({
                "ok": true,
                "mp4": out_mp4.display().to_string(),
                "gpu": rep.adapter_name,
                "width": rep.width,
                "height": rep.height,
                "fps": rep.fps,
                "frames": rep.frames_rendered,
                "render_fps": rep.effective_fps(),
                "audio_mixed_db": rep.audio_mixed_db
            }))
        }
        "vc_qa" => {
            let mp4 = args.get("mp4_path").and_then(|v| v.as_str()).context("Missing `mp4_path`")?;
            let mut cli = vec![mp4.to_string(), "--json".to_string()];
            if let Some(sh) = args.get("sheet_png").and_then(|v| v.as_str()) {
                cli.push("--sheet".to_string());
                cli.push(sh.to_string());
            }
            let stdout = run_python_tool("qa_frames.py", &cli)?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_voice_cast" => {
            let script = args
                .get("script_path")
                .and_then(|v| v.as_str())
                .context("Missing `script_path`")?;
            let out_dir = args
                .get("out_dir")
                .and_then(|v| v.as_str())
                .context("Missing `out_dir`")?;
            let mut cli = vec![
                "--script".to_string(),
                script.to_string(),
                "--out-dir".to_string(),
                out_dir.to_string(),
                "--json".to_string(),
            ];
            if let Some(m) = args.get("model_dir").and_then(|v| v.as_str())
                && !m.trim().is_empty()
            {
                cli.push("--model-dir".to_string());
                cli.push(m.to_string());
            }
            if args.get("placeholder").and_then(|v| v.as_bool()).unwrap_or(false) {
                cli.push("--placeholder".to_string());
            }
            if args.get("dry_run").and_then(|v| v.as_bool()).unwrap_or(false) {
                cli.push("--dry-run".to_string());
            }
            if let Some(seed) = args.get("seed").and_then(|v| v.as_i64()) {
                cli.push("--seed".to_string());
                cli.push(seed.to_string());
            }
            let stdout = run_python_tool("voice_cast.py", &cli)?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_new_project" => {
            let out_dir = PathBuf::from(
                args.get("out_dir")
                    .and_then(|v| v.as_str())
                    .context("Missing `out_dir`")?,
            );
            let title = args
                .get("title")
                .and_then(|v| v.as_str())
                .context("Missing `title`")?
                .to_string();
            let aspect = args
                .get("aspect")
                .and_then(|v| v.as_str())
                .unwrap_or("9:16")
                .to_string();
            let fps = args.get("fps").and_then(|v| v.as_u64()).unwrap_or(30) as u32;
            let rep = scaffold_project(&ScaffoldConfig {
                out_dir,
                title,
                aspect,
                fps,
            })?;
            Ok(json!({
                "ok": true,
                "project_dir": rep.project_dir.display().to_string(),
                "created_files": rep.created_files.iter().map(|p| p.display().to_string()).collect::<Vec<_>>()
            }))
        }
        "vc_captions" => {
            let ir_path = PathBuf::from(
                args.get("ir_path")
                    .and_then(|v| v.as_str())
                    .context("Missing `ir_path`")?,
            );
            let timeline_path = PathBuf::from(
                args.get("timeline_path")
                    .and_then(|v| v.as_str())
                    .context("Missing `timeline_path`")?,
            );
            let out_ir = PathBuf::from(
                args.get("out_ir")
                    .and_then(|v| v.as_str())
                    .context("Missing `out_ir`")?,
            );
            let loaded = load_input_ir(&ir_path)?;
            let mut film = match loaded {
                LoadedInput::Film { ir: f, .. } => f,
                LoadedInput::Scene { ir: s, .. } => wrap_scene_as_film(&s),
            };
            let tl_text = std::fs::read_to_string(&timeline_path)?;
            let mut cfg = CaptionConfig::default();
            if let Some(st) = args.get("style").and_then(|v| v.as_str()) {
                cfg.style = CaptionStyle::from_str_loose(st).with_context(|| {
                    format!("Unknown caption style `{st}` (expected editorial_karaoke, minimal_subtitle, cinema_lower_third)")
                })?;
            }
            if let Some(mw) = args.get("max_words").and_then(|v| v.as_u64()) {
                cfg.max_words_per_chunk = (mw as usize).clamp(1, 12);
            }
            if let Some(fs) = args.get("font_size").and_then(|v| v.as_f64()) {
                cfg.font_size = fs;
            }
            let chunks = apply_word_captions_to_film(&mut film, &tl_text, &cfg)?;
            if let Some(parent) = out_ir.parent()
                && !parent.as_os_str().is_empty()
            {
                std::fs::create_dir_all(parent)?;
            }
            std::fs::write(&out_ir, serde_json::to_string_pretty(&film)? + "\n")?;
            Ok(json!({
                "ok": true,
                "style": cfg.style.as_str(),
                "caption_chunks": chunks,
                "out_ir": out_ir.display().to_string()
            }))
        }
        "vc_browser_source" => {
            let action = args
                .get("action")
                .and_then(|v| v.as_str())
                .context("Missing `action`")?;
            let mut cli = vec![action.to_string()];
            match action {
                "doctor" => {}
                "search" => {
                    let q = args
                        .get("query")
                        .and_then(|v| v.as_str())
                        .context("Missing `query` for action='search'")?;
                    cli.push(q.to_string());
                    if let Some(lim) = args.get("limit").and_then(|v| v.as_u64()) {
                        cli.push("--limit".to_string());
                        cli.push(lim.to_string());
                    }
                }
                "scrape-gallery" | "read-url" => {
                    let u = args
                        .get("url")
                        .and_then(|v| v.as_str())
                        .context("Missing `url`")?;
                    cli.push(u.to_string());
                    if action == "scrape-gallery"
                        && let Some(lim) = args.get("limit").and_then(|v| v.as_u64())
                    {
                        cli.push("--limit".to_string());
                        cli.push(lim.to_string());
                    }
                }
                other => bail!("Unsupported vc_browser_source action `{other}`"),
            }
            cli.push("--json".to_string());
            let stdout = run_python_tool("browser_source.py", &cli)?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_shader_search" => {
            let action = args
                .get("action")
                .and_then(|v| v.as_str())
                .unwrap_or("search");
            let mut cli = Vec::new();
            match action {
                "collections" => {
                    cli.push("collections".to_string());
                }
                "inspect" => {
                    let sid = args
                        .get("shader_id")
                        .and_then(|v| v.as_str())
                        .context("Missing `shader_id` for action='inspect'")?;
                    cli.push("inspect".to_string());
                    cli.push(sid.to_string());
                }
                "search" => {
                    cli.push("search".to_string());
                    cli.push(args.get("query").and_then(|v| v.as_str()).unwrap_or("").to_string());
                    if let Some(col) = args.get("collection").and_then(|v| v.as_str())
                        && !col.trim().is_empty()
                    {
                        cli.push("--collection".to_string());
                        cli.push(col.to_string());
                    }
                    if let Some(d) = args.get("dialect").and_then(|v| v.as_str())
                        && !d.trim().is_empty()
                    {
                        cli.push("--dialect".to_string());
                        cli.push(d.to_string());
                    }
                    let lim = args.get("limit").and_then(|v| v.as_u64()).unwrap_or(20);
                    cli.push("--limit".to_string());
                    cli.push(lim.to_string());
                }
                other => bail!("Unsupported vc_shader_search action `{other}`"),
            }
            cli.push("--json".to_string());
            let stdout = run_python_tool("shader_gallery.py", &cli)?;
            Ok(serde_json::from_str(&stdout).unwrap_or_else(|_| json!({ "raw": stdout })))
        }
        "vc_shader_validate" => {
            let mut cfg = ShaderLayerConfig::default();
            if let Some(s) = args.get("src").and_then(|v| v.as_str()) {
                cfg.src = s.to_string();
            }
            if let Some(inl) = args.get("inline").and_then(|v| v.as_str())
                && !inl.trim().is_empty()
            {
                cfg.inline = Some(inl.to_string());
            }
            if let Some(yf) = args.get("y_flip").and_then(|v| v.as_bool()) {
                cfg.y_flip = yf;
            }
            let assets = AssetLibrary::new(Default::default(), None, true);
            let source = resolve_shader_source(&cfg, &assets)?;
            let compiled = transpile_glsl_to_wgsl(&source, cfg.y_flip)?;
            Ok(json!({
                "ok": true,
                "dialect": compiled.dialect,
                "uses_channels": compiled.uses_channels,
                "uniforms": compiled.uniforms,
                "wgsl_bytes": compiled.wgsl.len(),
                "lines": source.lines().count()
            }))
        }
        "vc_shader_preview" => {
            let out_png = PathBuf::from(
                args.get("out_png")
                    .and_then(|v| v.as_str())
                    .context("Missing `out_png`")?,
            );
            let mut cfg = ShaderLayerConfig::default();
            if let Some(s) = args.get("src").and_then(|v| v.as_str()) {
                cfg.src = s.to_string();
            }
            if let Some(inl) = args.get("inline").and_then(|v| v.as_str())
                && !inl.trim().is_empty()
            {
                cfg.inline = Some(inl.to_string());
            }
            if let Some(yf) = args.get("y_flip").and_then(|v| v.as_bool()) {
                cfg.y_flip = yf;
            }
            if let Some(umap) = args.get("uniforms").and_then(|v| v.as_object()) {
                for (k, v) in umap {
                    if let Some(f) = v.as_f64() {
                        cfg.uniforms.insert(k.clone(), AnimValue::Constant(f));
                    } else if let Some(b) = v.as_bool() {
                        cfg.uniforms
                            .insert(k.clone(), AnimValue::Constant(if b { 1.0 } else { 0.0 }));
                    }
                }
            }
            let width = args.get("width").and_then(|v| v.as_u64()).unwrap_or(640) as u32;
            let height = args.get("height").and_then(|v| v.as_u64()).unwrap_or(480) as u32;
            let time = args.get("time").and_then(|v| v.as_f64()).unwrap_or(1.2);
            let grade = args.get("look").and_then(|v| v.as_str()).and_then(|l| {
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
            let rep = render_shader_still_png(
                &cfg,
                width.clamp(64, 3840),
                height.clamp(64, 3840),
                time,
                grade.as_ref(),
                &mut assets,
                &out_png,
            )?;
            Ok(serde_json::to_value(&rep)?)
        }
        other => bail!("Unknown Video Cortex MCP tool `{other}`"),
    }
}

/// Process a single JSON-RPC 2.0 MCP message and return an optional response payload.
pub fn handle_mcp_request(req: &Value) -> Option<Value> {
    let method = req.get("method").and_then(|v| v.as_str()).unwrap_or("");
    let id = req.get("id").cloned();

    // JSON-RPC notifications have no `id` and expect no response.
    if id.is_none() {
        return None;
    }
    let id = id.unwrap();

    match method {
        "initialize" => Some(json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {
                    "tools": { "listChanged": false }
                },
                "serverInfo": {
                    "name": "video-cortex",
                    "version": env!("CARGO_PKG_VERSION")
                }
            }
        })),
        "ping" => Some(json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": {}
        })),
        "tools/list" => Some(json!({
            "jsonrpc": "2.0",
            "id": id,
            "result": {
                "tools": tool_definitions()
            }
        })),
        "tools/call" => {
            let params = req.get("params").cloned().unwrap_or(json!({}));
            let tool_name = params.get("name").and_then(|v| v.as_str()).unwrap_or("");
            let tool_args = params.get("arguments").cloned().unwrap_or(json!({}));
            match handle_tool_call(tool_name, &tool_args) {
                Ok(val) => Some(json!({
                    "jsonrpc": "2.0",
                    "id": id,
                    "result": {
                        "content": [{
                            "type": "text",
                            "text": serde_json::to_string_pretty(&val).unwrap_or_else(|_| val.to_string())
                        }],
                        "isError": false
                    }
                })),
                Err(e) => Some(json!({
                    "jsonrpc": "2.0",
                    "id": id,
                    "result": {
                        "content": [{
                            "type": "text",
                            "text": format!("ERROR: {e:#}")
                        }],
                        "isError": true
                    }
                })),
            }
        }
        _ => Some(json!({
            "jsonrpc": "2.0",
            "id": id,
            "error": {
                "code": -32601,
                "message": format!("Method not found: {method}")
            }
        })),
    }
}

/// Run the newline-delimited stdio JSON-RPC 2.0 MCP server loop until EOF.
pub fn run_mcp_stdio() -> Result<()> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = stdout.lock();

    for line_res in stdin.lock().lines() {
        let line = line_res.context("MCP stdin read error")?;
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        let req: Value = match serde_json::from_str(trimmed) {
            Ok(v) => v,
            Err(e) => {
                let err = json!({
                    "jsonrpc": "2.0",
                    "id": Value::Null,
                    "error": { "code": -32700, "message": format!("Parse error: {e}") }
                });
                writeln!(out, "{}", serde_json::to_string(&err)?)?;
                out.flush()?;
                continue;
            }
        };
        if let Some(resp) = handle_mcp_request(&req) {
            writeln!(out, "{}", serde_json::to_string(&resp)?)?;
            out.flush()?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mcp_initialize_list_and_catalog_call_work() {
        let init = handle_mcp_request(&json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}))
            .expect("init response");
        assert_eq!(init["result"]["serverInfo"]["name"], "video-cortex");

        let list = handle_mcp_request(&json!({"jsonrpc":"2.0","id":2,"method":"tools/list"}))
            .expect("tools/list response");
        let tools = list["result"]["tools"].as_array().expect("tools array");
        assert_eq!(tools.len(), 16);

        let call = handle_mcp_request(&json!({
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/call",
            "params": { "name": "vc_catalog", "arguments": { "category": "looks" } }
        }))
        .expect("vc_catalog response");
        assert_eq!(call["result"]["isError"], false);
        let text = call["result"]["content"][0]["text"].as_str().unwrap();
        assert!(text.contains("kodak_500t"));
    }
}
