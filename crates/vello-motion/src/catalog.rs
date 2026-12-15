//! Machine-Readable & Human-Readable Engine Discovery Catalog + GPU Look Specimen Generator.
//!
//! Ensures neither AI agents nor human directors are ever blind to Video Cortex's
//! looks, Vizvim photochemical film stocks, GPU transitions, audio transition DSP, or modal SFX.

use crate::assets::AssetLibrary;
use crate::fonts::FontLibrary;
use crate::gpu::{CinemaSliceSubmission, HeadlessGpu};
use crate::grade::{CinemaGradeConfig, LookPresetMeta, builtin_look_presets};
use crate::ir::SceneIr;
use crate::render::append_frame_scene_with_assets;
use crate::timeline::{FilmIr, StaticBackdropCache, TransitionKind};
use anyhow::{Context, Result, bail};
use image::{ImageBuffer, Rgba, imageops};
use serde::Serialize;
use std::path::Path;
use vello::{AaConfig, Scene};

#[derive(Debug, Clone, Serialize)]
pub struct CatalogItem {
    pub id: &'static str,
    pub name: &'static str,
    pub category: &'static str,
    pub summary: &'static str,
    pub recommended_for: &'static str,
    pub tags: &'static [&'static str],
    #[serde(skip_serializing_if = "Option::is_none")]
    pub default_overlap_frames: Option<u32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub auto_sfx: Option<&'static str>,
    pub dsl_snippet: &'static str,
}

#[derive(Debug, Clone, Serialize)]
pub struct EngineCatalog {
    pub engine: &'static str,
    pub discovery_commands: Vec<&'static str>,
    pub looks: Vec<LookPresetMeta>,
    pub film_stocks: Vec<CatalogItem>,
    pub film_gauges: Vec<CatalogItem>,
    pub tone_mappers: Vec<CatalogItem>,
    pub video_formats: Vec<CatalogItem>,
    pub editorial_styles: Vec<CatalogItem>,
    pub aspect_mattes: Vec<CatalogItem>,
    pub transitions: Vec<CatalogItem>,
    pub audio_transitions: Vec<CatalogItem>,
    pub sfx: Vec<CatalogItem>,
}

pub fn build_engine_catalog() -> EngineCatalog {
    EngineCatalog {
        engine: "video-cortex (vello-motion + Vizvim photochemical film + GPU transitions + 48kHz audio DSP)",
        discovery_commands: vec![
            "video-cortex catalog --json",
            "video-cortex catalog --category looks",
            "video-cortex catalog --category transitions",
            "video-cortex catalog --category audio",
            "video-cortex catalog --search archival",
            "video-cortex preview-looks --ir <film.json> --out /var/tmp/looks_sheet.png",
        ],
        looks: builtin_look_presets(),
        film_stocks: vec![
            CatalogItem {
                id: "kodak_500t",
                name: "Kodak Vision3 500T -> 2383",
                category: "film_stock",
                summary: "Tungsten negative H&D curve with DIR couplers, LAD printer lights, and Kodak 2383 print density.",
                recommended_for: "Night interiors, prestige biographical drama, warm/cool tungsten lighting.",
                tags: &["kodak", "tungsten", "2383", "35mm"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "kodak_500t", "halation": 0.85, "grain": 0.65 }"#,
            },
            CatalogItem {
                id: "kodak_250d",
                name: "Kodak Vision3 250D -> 2383",
                category: "film_stock",
                summary: "Daylight balanced Vision3 negative printed onto 2383 with golden highlights and clean skin tones.",
                recommended_for: "Daytime documentaries, outdoor archival stories, sunny product showcases.",
                tags: &["kodak", "daylight", "2383"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "kodak_250d", "halation": 0.45, "grain": 0.5 }"#,
            },
            CatalogItem {
                id: "eastman_5254",
                name: "Eastman 5254 (1968-77 100T)",
                category: "film_stock",
                summary: "Classic 1970s cinema negative with richer amber-red couplers and chunkier RMS granularity.",
                recommended_for: "1960s-70s historical dramas, Barry Lyndon candlelight, racing & industrial archives.",
                tags: &["70s", "archival", "5254", "warm"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "eastman_5254", "film_gauge": "mm16", "halation": 1.0 }"#,
            },
            CatalogItem {
                id: "bw_pan_noir",
                name: "B&W Panchromatic Noir",
                category: "film_stock",
                summary: "Classic panchromatic monochrome negative print with crisp silver contrast.",
                recommended_for: "Crime/investigative flashbacks, archival newspapers, stark portraits.",
                tags: &["bw", "noir", "mono"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "bw_pan_noir", "grain": 0.8 }"#,
            },
            CatalogItem {
                id: "bw_ortho",
                name: "B&W Orthochromatic Vintage",
                category: "film_stock",
                summary: "Blue-sensitive early-century monochrome emulsion (dark reds, luminous skies).",
                recommended_for: "Pre-1930s archival photography, silent-film flashbacks.",
                tags: &["bw", "vintage", "silent"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "bw_ortho", "film_age": 0.5 }"#,
            },
            CatalogItem {
                id: "ektachrome_100",
                name: "Kodak Ektachrome E100 Slide",
                category: "film_stock",
                summary: "Transparency reversal S-curve with punchy jewel tones and clean dark shadows.",
                recommended_for: "Magazine photography, vivid mid-century travel & design chapters.",
                tags: &["slide", "reversal", "vivid"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "ektachrome_100", "grain": 0.4 }"#,
            },
            CatalogItem {
                id: "aerochrome_ir",
                name: "Kodak Aerochrome IR",
                category: "film_stock",
                summary: "False-color infrared reversal mapping foliage/greens to vivid crimson/magenta.",
                recommended_for: "Surreal sequences, sci-fi essays, stylized experimental documentary beats.",
                tags: &["infrared", "stylized", "magenta"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "aerochrome_ir" }"#,
            },
            CatalogItem {
                id: "two_strip",
                name: "Two-Strip Technicolor",
                category: "film_stock",
                summary: "1930s two-color cyan/orange bipack dye density print.",
                recommended_for: "Early aviation/automotive history, stylized retro flashbacks.",
                tags: &["technicolor", "1930s", "vintage"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "two_strip", "gate_weave": 0.3 }"#,
            },
            CatalogItem {
                id: "faded_archival",
                name: "Faded Archival Print",
                category: "film_stock",
                summary: "Differential cyan/magenta dye fade + warm base stain modeled on aged 2383 prints.",
                recommended_for: "Nostalgic 1970s memories, home-movie flashbacks.",
                tags: &["faded", "70s", "archival"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "faded_archival", "light_leak": 0.3 }"#,
            },
            CatalogItem {
                id: "bleach_bypass",
                name: "Bleach Bypass (Silver Retention)",
                category: "film_stock",
                summary: "Retained metallic silver density added on top of color print for steely contrast.",
                recommended_for: "Tension, rivalries, mechanical/finance thrillers.",
                tags: &["thriller", "gritty", "contrast"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "bleach_bypass", "saturation": 0.8 }"#,
            },
            CatalogItem {
                id: "agfachrome",
                name: "Agfachrome Slide",
                category: "film_stock",
                summary: "European reversal look with cyan-leaning shadows, creamy highlights, muted reds.",
                recommended_for: "European cinema, architectural & design stories.",
                tags: &["slide", "european", "cyan"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""grade": { "film_stock": "agfachrome" }"#,
            },
        ],
        film_gauges: vec![
            CatalogItem {
                id: "super8",
                name: "Super 8 (4.01 mm)",
                category: "film_gauge",
                summary: "Heavy organic grain & pronounced gate weave/halation scale.",
                recommended_for: "Home-movie memories, raw archival inserts.",
                tags: &["8mm", "heavy_grain"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""film_gauge": "super8""#,
            },
            CatalogItem {
                id: "mm16",
                name: "16mm Documentary (7.49 mm)",
                category: "film_gauge",
                summary: "Classic tactile documentary grain & halation radius.",
                recommended_for: "1960s-70s archival docs, gritty portraits.",
                tags: &["16mm", "documentary"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""film_gauge": "mm16""#,
            },
            CatalogItem {
                id: "super35",
                name: "Super 35 Cinema (18.66 mm)",
                category: "film_gauge",
                summary: "Standard theatrical 35mm cinema grain and subtle halation.",
                recommended_for: "Prestige cinema & modern documentary features.",
                tags: &["35mm", "cinema"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""film_gauge": "super35""#,
            },
            CatalogItem {
                id: "mm65",
                name: "65mm Large Format (23.01 mm)",
                category: "film_gauge",
                summary: "Ultra-fine large-format grain and razor-clean halation.",
                recommended_for: "Epic widescreen shots, ultra-clean technical cinema.",
                tags: &["65mm", "imax", "clean"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""film_gauge": "mm65""#,
            },
        ],
        tone_mappers: vec![
            CatalogItem {
                id: "agx",
                name: "AgX (Troy Sobotka)",
                category: "tone_mapper",
                summary: "Modern filmic DRT with inset/outset gamut compression — zero neon highlight skew.",
                recommended_for: "Default for modern cinema, HDR 3D sparks, saturated reds & blues.",
                tags: &["modern", "hdr", "recommended"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""tone_mapper": "agx""#,
            },
            CatalogItem {
                id: "open_drt",
                name: "OpenDRT (Jed Smith)",
                category: "tone_mapper",
                summary: "Achromatic hyperbolic tone scale with smooth highlight purity compression.",
                recommended_for: "Natural skin tones, documentary realism, high-contrast lighting.",
                tags: &["documentary", "skin_tones"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""tone_mapper": "open_drt""#,
            },
            CatalogItem {
                id: "aces",
                name: "ACES Filmic (Narkowicz)",
                category: "tone_mapper",
                summary: "High-contrast punchy legacy filmic curve (backward-compatible default).",
                recommended_for: "Legacy scenes or punchy high-saturation graphics.",
                tags: &["legacy", "punchy"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""tone_mapper": "aces""#,
            },
            CatalogItem {
                id: "linear",
                name: "Linear Passthrough",
                category: "tone_mapper",
                summary: "Uncompressed clamped linear -> sRGB for exact brand-color UI graphics.",
                recommended_for: "Strict brand-color diagrams when no highlight roll-off is wanted.",
                tags: &["ui", "exact"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""tone_mapper": "linear""#,
            },
        ],
        video_formats: vec![
            CatalogItem {
                id: "vhs",
                name: "VHS (525-line NTSC)",
                category: "video_format",
                summary: "Wide chroma delay smear, TBC jitter, head-switch tear, occasional tape dropout.",
                recommended_for: "1980s-90s home video, found footage, retro tech history.",
                tags: &["vhs", "90s", "analog"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""video_format": "vhs", "video_amount": 0.85"#,
            },
            CatalogItem {
                id: "hi8",
                name: "Hi8 Camcorder",
                category: "video_format",
                summary: "Sharper than VHS with softer chroma smear and mild camcorder wobble.",
                recommended_for: "Late-90s personal diaries & investigative camcorder inserts.",
                tags: &["hi8", "camcorder"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""video_format": "hi8", "video_amount": 0.8"#,
            },
            CatalogItem {
                id: "mini_dv",
                name: "MiniDV 4:1:1",
                category: "video_format",
                summary: "Early-2000s digital camcorder 4:1:1 chroma footprint with crisp luma.",
                recommended_for: "2000s indie docs, startup garage origin stories.",
                tags: &["2000s", "minidv"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""video_format": "mini_dv", "video_amount": 0.8"#,
            },
            CatalogItem {
                id: "betacam",
                name: "Betacam SP Broadcast",
                category: "video_format",
                summary: "Clean broadcast-grade TBC tape look with subtle chroma softening.",
                recommended_for: "1980s-90s TV interviews & broadcast archival clips.",
                tags: &["broadcast", "news"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""video_format": "betacam", "video_amount": 0.75"#,
            },
            CatalogItem {
                id: "tube_70s",
                name: "1970s CRT Tube",
                category: "video_format",
                summary: "Warm phosphor scanlines, gentle hum bar, and soft broadcast optics.",
                recommended_for: "1970s TV newsroom reconstructions & vintage computing.",
                tags: &["crt", "70s", "broadcast"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""video_format": "tube_70s", "video_amount": 0.85"#,
            },
        ],
        editorial_styles: vec![
            CatalogItem {
                id: "chiaroscuro",
                name: "Chiaroscuro (Vizvim Codex)",
                category: "editorial_style",
                summary: "Raking key-light height-field relighting + Caravaggio umber shadows.",
                recommended_for: "Dramatic archival portrait reveals and biographical turning points.",
                tags: &["portrait", "dramatic", "relight"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""editorial_style": "chiaroscuro", "editorial_amount": 0.72"#,
            },
            CatalogItem {
                id: "sfumato",
                name: "Sfumato (Vizvim Codex)",
                category: "editorial_style",
                summary: "Edge-dissolving atmospheric smoke veil with warm old-master varnish glaze.",
                recommended_for: "Dreamlike flashbacks, philosophical essays, art history.",
                tags: &["painterly", "soft", "haze"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""editorial_style": "sfumato", "editorial_amount": 0.65"#,
            },
            CatalogItem {
                id: "codex_ink",
                name: "Codex Ink (Vizvim Codex)",
                category: "editorial_style",
                summary: "8 fps boiled diagonal ink hatching + contour lines on warm vellum.",
                recommended_for: "Notebook inventions, Leonardo/patent drawings, historical sketches.",
                tags: &["ink", "drawing", "sketch"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""editorial_style": "codex_ink", "editorial_amount": 0.85"#,
            },
            CatalogItem {
                id: "banknote_engraving",
                name: "Banknote Engraving (Vizvim Codex)",
                category: "editorial_style",
                summary: "Engraved line-screen + indigo/vellum print preserving vermillion red accents.",
                recommended_for: "Finance, economics, investigative explainers, legal/patent docs.",
                tags: &["finance", "engraving", "editorial"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""editorial_style": "banknote_engraving", "editorial_amount": 0.88"#,
            },
        ],
        aspect_mattes: vec![
            CatalogItem {
                id: "scope_239",
                name: "2.39:1 Cinemascope",
                category: "aspect_matte",
                summary: "Anamorphic theatrical letterbox bars.",
                recommended_for: "Trailers, dramatic cinema chapters.",
                tags: &["scope", "letterbox"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""aspect_matte": "scope_239""#,
            },
            CatalogItem {
                id: "widescreen_185",
                name: "1.85:1 Theatrical Flat",
                category: "aspect_matte",
                summary: "Standard theatrical widescreen matte.",
                recommended_for: "Classic cinema framing.",
                tags: &["widescreen"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""aspect_matte": "widescreen_185""#,
            },
            CatalogItem {
                id: "academy_137",
                name: "1.37:1 Archival Academy",
                category: "aspect_matte",
                summary: "Classic 4:3/1.37 archival film gate pillarbox.",
                recommended_for: "Vintage 16mm/35mm archival segments.",
                tags: &["archival", "vintage"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""aspect_matte": "academy_137""#,
            },
            CatalogItem {
                id: "square_11",
                name: "1:1 Square Matte",
                category: "aspect_matte",
                summary: "Square medium-format photo framing.",
                recommended_for: "Polaroid / medium-format still chapters.",
                tags: &["square", "photo"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""aspect_matte": "square_11""#,
            },
        ],
        transitions: vec![
            CatalogItem {
                id: "cut",
                name: "Hard Cut",
                category: "editorial",
                summary: "Instant editorial cut (pair with J-cut / L-cut audio for seamless pacing).",
                recommended_for: "80% of narrative cuts and dialogue exchanges.",
                tags: &["editorial", "fast"],
                default_overlap_frames: Some(0),
                auto_sfx: None,
                dsl_snippet: r#""transition": "cut", "overlap_prev_frames": 0"#,
            },
            CatalogItem {
                id: "crossfade",
                name: "Perceptual Crossfade",
                category: "editorial",
                summary: "Smooth cubic-eased dissolve on GPU.",
                recommended_for: "Passage of time, gentle thematic bridges.",
                tags: &["editorial", "smooth"],
                default_overlap_frames: Some(18),
                auto_sfx: None,
                dsl_snippet: r#""transition": "crossfade", "overlap_prev_frames": 18"#,
            },
            CatalogItem {
                id: "luma_fade",
                name: "Luma Fade (Darks First)",
                category: "editorial",
                summary: "Invisible organic dissolve where shadow luminance bleeds into the next shot first.",
                recommended_for: "Prestige documentaries, moody B-roll montages, interview cuts.",
                tags: &["documentary", "invisible", "recommended"],
                default_overlap_frames: Some(22),
                auto_sfx: None,
                dsl_snippet: r#""transition": "luma_fade", "overlap_prev_frames": 22"#,
            },
            CatalogItem {
                id: "luma_fade_bright",
                name: "Luma Fade (Highlights First)",
                category: "editorial",
                summary: "Bright highlights bloom into the incoming shot first.",
                recommended_for: "Dreamlike reveals, sunlit transitions.",
                tags: &["documentary", "bright"],
                default_overlap_frames: Some(22),
                auto_sfx: None,
                dsl_snippet: r#""transition": "luma_fade_bright", "overlap_prev_frames": 22"#,
            },
            CatalogItem {
                id: "whip_pan_left",
                name: "Whip Pan Left",
                category: "kinetic",
                summary: "13-tap directional velocity blur + exponential camera whip left.",
                recommended_for: "Energetic chapter shifts, modern doc montages, geographical jumps.",
                tags: &["whip", "fast", "kinetic", "recommended"],
                default_overlap_frames: Some(12),
                auto_sfx: Some("WhipWhoosh (stereo pan +0.75 -> -0.75)"),
                dsl_snippet: r#""transition": "whip_pan_left", "overlap_prev_frames": 12"#,
            },
            CatalogItem {
                id: "whip_pan_right",
                name: "Whip Pan Right",
                category: "kinetic",
                summary: "13-tap directional velocity blur + exponential camera whip right.",
                recommended_for: "Action/counter-action cuts, returning to prior location.",
                tags: &["whip", "fast", "kinetic"],
                default_overlap_frames: Some(12),
                auto_sfx: Some("WhipWhoosh (stereo pan -0.75 -> +0.75)"),
                dsl_snippet: r#""transition": "whip_pan_right", "overlap_prev_frames": 12"#,
            },
            CatalogItem {
                id: "whip_pan_up",
                name: "Whip Pan Up",
                category: "kinetic",
                summary: "Vertical upward whip pan with directional motion blur.",
                recommended_for: "Vertical 9:16 Reels/Shorts transitions, sky/tower reveals.",
                tags: &["whip", "vertical", "shorts"],
                default_overlap_frames: Some(12),
                auto_sfx: Some("WhipWhoosh (center)"),
                dsl_snippet: r#""transition": "whip_pan_up", "overlap_prev_frames": 12"#,
            },
            CatalogItem {
                id: "whip_pan_down",
                name: "Whip Pan Down",
                category: "kinetic",
                summary: "Vertical downward whip pan with directional motion blur.",
                recommended_for: "Vertical 9:16 Reels/Shorts drops into diagrams or mechanical close-ups.",
                tags: &["whip", "vertical", "shorts"],
                default_overlap_frames: Some(12),
                auto_sfx: Some("WhipWhoosh (center)"),
                dsl_snippet: r#""transition": "whip_pan_down", "overlap_prev_frames": 12"#,
            },
            CatalogItem {
                id: "optical_cross_zoom",
                name: "Optical Cross-Zoom",
                category: "kinetic",
                summary: "16-tap radial optical zoom blur punch with subtle chromatic edge split.",
                recommended_for: "Zooming into maps, parts, blueprints, or dramatic revelations.",
                tags: &["zoom", "punch", "investigative", "recommended"],
                default_overlap_frames: Some(14),
                auto_sfx: Some("TensionRiser -> SubDrop on landing"),
                dsl_snippet: r#""transition": "optical_cross_zoom", "overlap_prev_frames": 14"#,
            },
            CatalogItem {
                id: "film_burn",
                name: "Film Burn / Light Leak Flash",
                category: "analog_film",
                summary: "Vizvim organic multi-octave thermal celluloid burn + amber/red edge light leak.",
                recommended_for: "Historical documentaries, archival flashbacks, memory sequences.",
                tags: &["film", "archival", "warm", "recommended"],
                default_overlap_frames: Some(18),
                auto_sfx: Some("SparkCrackle"),
                dsl_snippet: r#""transition": "film_burn", "overlap_prev_frames": 18"#,
            },
            CatalogItem {
                id: "anamorphic_streak_wipe",
                name: "Anamorphic Streak Wipe",
                category: "analog_film",
                summary: "Horizontal blue/white anamorphic lens flare sweeping across the cut.",
                recommended_for: "Prestige trailers, tech reveals, sleek night-scene transitions.",
                tags: &["anamorphic", "flare", "cinema"],
                default_overlap_frames: Some(18),
                auto_sfx: Some("WhipWhoosh (high-pitched)"),
                dsl_snippet: r#""transition": "anamorphic_streak_wipe", "overlap_prev_frames": 18"#,
            },
            CatalogItem {
                id: "aperture_iris",
                name: "8-Blade Aperture Iris",
                category: "analog_film",
                summary: "Polygonal 8-blade cinema iris close/open with soft bokeh feather.",
                recommended_for: "Vintage archival chapters, spotlight reveals, storybook beats.",
                tags: &["iris", "vintage", "optics"],
                default_overlap_frames: Some(20),
                auto_sfx: Some("MechanicalRatchet"),
                dsl_snippet: r#""transition": "aperture_iris", "overlap_prev_frames": 20"#,
            },
            CatalogItem {
                id: "film_splice_jump",
                name: "16mm Film Splice Jump",
                category: "analog_film",
                summary: "Archival 2-frame gate jump + dark splice frame line + emulsion flash.",
                recommended_for: "16mm/Super 8 archival reel cuts, raw documentary rhythm.",
                tags: &["16mm", "archival", "splice"],
                default_overlap_frames: Some(10),
                auto_sfx: Some("SparkCrackle"),
                dsl_snippet: r#""transition": "film_splice_jump", "overlap_prev_frames": 10"#,
            },
            CatalogItem {
                id: "dip_to_white",
                name: "Dip to White (Shutter Flash)",
                category: "editorial",
                summary: "Warm photographic shutter flash peaking at cut midpoint.",
                recommended_for: "Camera-shutter beats, archival photo transitions, eureka reveals.",
                tags: &["flash", "shutter", "editorial"],
                default_overlap_frames: Some(14),
                auto_sfx: Some("ReverseReverb swell + soft Brass MetallicImpact"),
                dsl_snippet: r#""transition": "dip_to_white", "overlap_prev_frames": 14"#,
            },
            CatalogItem {
                id: "fade_to_black",
                name: "Dip to Black",
                category: "editorial",
                summary: "Smooth dramatic dip through pure black between acts.",
                recommended_for: "Act breaks, solemn pauses, epilogues.",
                tags: &["act_break", "dramatic"],
                default_overlap_frames: Some(24),
                auto_sfx: None,
                dsl_snippet: r#""transition": "fade_to_black", "overlap_prev_frames": 24"#,
            },
            CatalogItem {
                id: "slide_push_left",
                name: "Slide Push Left",
                category: "editorial",
                summary: "Clean cubic camera slide push left with subtle motion blur.",
                recommended_for: "Explainers, timeline comparisons, clean graphic slides.",
                tags: &["explainer", "clean"],
                default_overlap_frames: Some(16),
                auto_sfx: Some("PaperSwish (-0.35)"),
                dsl_snippet: r#""transition": "slide_push_left", "overlap_prev_frames": 16"#,
            },
            CatalogItem {
                id: "slide_push_right",
                name: "Slide Push Right",
                category: "editorial",
                summary: "Clean cubic camera slide push right with subtle motion blur.",
                recommended_for: "Reverse comparisons, returning to previous diagram.",
                tags: &["explainer", "clean"],
                default_overlap_frames: Some(16),
                auto_sfx: Some("PaperSwish (+0.35)"),
                dsl_snippet: r#""transition": "slide_push_right", "overlap_prev_frames": 16"#,
            },
            CatalogItem {
                id: "wipe_left",
                name: "Feathered Wipe Left",
                category: "editorial",
                summary: "Soft-edged horizontal cinema wipe.",
                recommended_for: "Before/after reveals and split comparisons.",
                tags: &["wipe", "comparison"],
                default_overlap_frames: Some(16),
                auto_sfx: None,
                dsl_snippet: r#""transition": "wipe_left", "overlap_prev_frames": 16"#,
            },
            CatalogItem {
                id: "tape_drop",
                name: "VHS Tape Drop",
                category: "broadcast_stylized",
                summary: "Tracking band sweep + horizontal chroma shear + static snow burst.",
                recommended_for: "1980s-90s archival tape cuts, found-footage transitions.",
                tags: &["vhs", "tape", "retro"],
                default_overlap_frames: Some(14),
                auto_sfx: Some("TapeStop spin-down + analog hiss"),
                dsl_snippet: r#""transition": "tape_drop", "overlap_prev_frames": 14"#,
            },
            CatalogItem {
                id: "glitch_split",
                name: "Glitch RGB Split",
                category: "broadcast_stylized",
                summary: "Horizontal block row displacement + RGB channel split burst.",
                recommended_for: "Cyber, AI, investigative tech, fast rhythmic cuts.",
                tags: &["glitch", "tech", "fast"],
                default_overlap_frames: Some(10),
                auto_sfx: Some("LaserSlice + DataClick"),
                dsl_snippet: r#""transition": "glitch_split", "overlap_prev_frames": 10"#,
            },
            CatalogItem {
                id: "directional_warp",
                name: "Directional Warp",
                category: "broadcast_stylized",
                summary: "Fluid directional perspective warp dissolve (`gl-transitions`).",
                recommended_for: "Time jumps, psychological beats, dreamlike transitions.",
                tags: &["warp", "stylized"],
                default_overlap_frames: Some(20),
                auto_sfx: None,
                dsl_snippet: r#""transition": "directional_warp", "overlap_prev_frames": 20"#,
            },
        ],
        audio_transitions: vec![
            CatalogItem {
                id: "equal_power_crossfade",
                name: "Equal-Power Crossfade (`fade_curve: equal_power`)",
                category: "audio_dsp",
                summary: "Constant-power sin/cos crossfade law eliminating the -3 dB midpoint dip.",
                recommended_for: "All overlapping music stems, room tone, and voice fades (default).",
                tags: &["crossfade", "default"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""fade_curve": "equal_power""#,
            },
            CatalogItem {
                id: "j_cut",
                name: "Editorial J-Cut (`j_cut_sec`)",
                category: "audio_editorial",
                summary: "Incoming scene narration/ambience enters N seconds BEFORE the visual cut.",
                recommended_for: "Making documentary cuts feel cinematic and fluid instead of slide-decky.",
                tags: &["j_cut", "editorial", "recommended"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""audio_transition": { "j_cut_sec": 0.65 }"#,
            },
            CatalogItem {
                id: "l_cut",
                name: "Editorial L-Cut (`l_cut_sec`)",
                category: "audio_editorial",
                summary: "Outgoing scene score/ambience lingers N seconds AFTER the visual cut.",
                recommended_for: "Carrying emotional weight into the next visual reaction shot.",
                tags: &["l_cut", "editorial", "recommended"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""audio_transition": { "l_cut_sec": 0.80 }"#,
            },
            CatalogItem {
                id: "filter_sweep",
                name: "Resonant SVF Filter Sweep",
                category: "audio_dsp",
                summary: "2-pole State Variable Filter (`low_pass_open`, `low_pass_close`, `high_pass_open`, `high_pass_close`).",
                recommended_for: "Opening muffled underwater/radio underscore into full-spectrum reveal.",
                tags: &["filter", "sweep", "dsp"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""audio_transition": { "filter_sweep": "low_pass_open", "sweep_dur_sec": 0.85 }"#,
            },
            CatalogItem {
                id: "reverse_reverb",
                name: "Reverse-Reverb Pre-Swell",
                category: "audio_dsp",
                summary: "Time-reversed Schroeder stereo reverb crescendo locking peak to the exact cut frame.",
                recommended_for: "Anticipatory suction before title cards, chapter hits, or shutter flashes.",
                tags: &["reverb", "swell", "cinematic"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""audio_transition": { "reverse_reverb": true, "reverse_reverb_dur_sec": 0.65 }"#,
            },
            CatalogItem {
                id: "tape_stop",
                name: "Analog Tape Stop Spin-Down",
                category: "audio_dsp",
                summary: "Variable-rate pitch deceleration (`1.0x -> 0.06x`) right into the cut.",
                recommended_for: "Record-scratch interrupts, VHS tape drops, dramatic reality shifts.",
                tags: &["tape", "retro", "interrupt"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""audio_transition": { "tape_stop": true, "tape_stop_dur_sec": 0.42 }"#,
            },
            CatalogItem {
                id: "auto_transition_sfx",
                name: "Auto-Coupled A/V Transition SFX",
                category: "audio_dsp",
                summary: "Automatically binds stereo-panned Foley (WhipWhoosh, SparkCrackle, SubDrop, TapeStop) to video transitions.",
                recommended_for: "Instant cinematic sound design without manually timestamping every cut.",
                tags: &["auto", "foley", "recommended"],
                default_overlap_frames: None,
                auto_sfx: None,
                dsl_snippet: r#""audio_map": { "auto_transition_sfx": true }"#,
            },
        ],
        sfx: vec![
            CatalogItem { id: "metallic_impact", name: "Metallic Impact (Kirchhoff Modal)", category: "foley", summary: "Steel/Brass/Aluminum/Iron modal strike.", recommended_for: "Machinery, steel doors, clutch plates.", tags: &["metal", "impact"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"metallic_impact","material":"steel","size":1.2}"# },
            CatalogItem { id: "coin_drop", name: "Coin Drop", category: "foley", summary: "Multi-bounce metallic ring decay.", recommended_for: "Price tags, currency, finance beats.", tags: &["money", "metal"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"coin_drop","bounces":5}"# },
            CatalogItem { id: "door_slam", name: "Heavy Door Slam", category: "foley", summary: "Low-frequency cavity thump + latch click.", recommended_for: "Factory doors, dramatic scene closes.", tags: &["door", "impact"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"door_slam","weight":1.2}"# },
            CatalogItem { id: "mechanical_ratchet", name: "Mechanical Ratchet", category: "foley", summary: "Click-train precision gear/shutter ratchet.", recommended_for: "Gears, camera irises, precision tools.", tags: &["gear", "click"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"mechanical_ratchet","clicks":8}"# },
            CatalogItem { id: "whip_whoosh", name: "Whip Whoosh (Stereo Pan)", category: "foley", summary: "Doppler-swept air whoosh with start->end stereo pan.", recommended_for: "Whip pans, fast camera moves.", tags: &["whoosh", "pan"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"whip_whoosh","pan_start":-0.8,"pan_end":0.8}"# },
            CatalogItem { id: "engine_rev", name: "Multi-Cylinder Engine Rev", category: "foley", summary: "Harmonic combustion sweep from start -> peak -> idle RPM.", recommended_for: "Automotive documentaries, mechanical climax.", tags: &["engine", "car"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"engine_rev","cylinders":12,"peak_rpm":6800}"# },
            CatalogItem { id: "tension_riser", name: "Tension Riser", category: "foley", summary: "Harmonic cluster + filtered air crescendo.", recommended_for: "Building into a reveal or cross-zoom.", tags: &["riser", "tension"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"tension_riser","dur_s":1.6}"# },
            CatalogItem { id: "sub_drop", name: "Cinema Sub-Bass Drop", category: "foley", summary: "84 Hz -> 27 Hz punchy cinema boom.", recommended_for: "Title hits, dramatic turning points.", tags: &["sub", "boom"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"sub_drop","dur_s":0.6}"# },
            CatalogItem { id: "paper_snap", name: "Paper / Price Tag Snap", category: "foley", summary: "Crisp physical card/parchment snap.", recommended_for: "Polaroid drops, archival documents, price tags.", tags: &["paper", "card"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"paper_snap","stiffness":0.8}"# },
            CatalogItem { id: "spark_crackle", name: "Spark / Film Crackle", category: "foley", summary: "Stochastic friction arc / celluloid crackle.", recommended_for: "Sparks, welding, film burns, vintage splices.", tags: &["spark", "film"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"spark_crackle","dur_s":0.5}"# },
            CatalogItem { id: "paper_swish", name: "Paper Swish", category: "editorial_sfx", summary: "Soft editorial slide whoosh.", recommended_for: "Slide transitions, card entrances.", tags: &["soft", "ui"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"paper_swish"}"# },
            CatalogItem { id: "stamp_thud", name: "Stamp Thud", category: "editorial_sfx", summary: "Crisp ink-stamp emphasis hit.", recommended_for: "Verdicts, badges, headlines.", tags: &["stamp", "hit"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"stamp_thud"}"# },
            CatalogItem { id: "laser_slice", name: "Laser / Glitch Slice", category: "editorial_sfx", summary: "Sharp high-tech sweep cut.", recommended_for: "Glitch cuts, diagram slices.", tags: &["tech", "slice"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"laser_slice"}"# },
            CatalogItem { id: "chime", name: "Warm Chime", category: "editorial_sfx", summary: "Clean harmonic notification bell.", recommended_for: "Insight highlights, callouts.", tags: &["bell", "clean"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"chime","freq_hz":660}"# },
            CatalogItem { id: "bit_cascade", name: "Bit Cascade", category: "editorial_sfx", summary: "Crisp micro-transient digital cascade tick.", recommended_for: "Counters, telemetry, glitch cuts, code lines.", tags: &["tick", "data", "glitch"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"bit_cascade","pitch_mul":1.0}"# },
            CatalogItem { id: "sonar_ping", name: "Sonar Ping", category: "editorial_sfx", summary: "Resonant locator ping.", recommended_for: "Map pins, radar callouts.", tags: &["map", "ping"], default_overlap_frames: None, auto_sfx: None, dsl_snippet: r#"{"type":"sonar_ping","freq_hz":920}"# },
        ],
    }
}

/// Filter catalog items by optional `--category` and `--search` substring, returning pretty terminal text.
pub fn format_catalog_human(cat: &EngineCatalog, category: Option<&str>, search: Option<&str>) -> String {
    let cat_norm = category.map(|s| s.trim().to_ascii_lowercase());
    let q = search.map(|s| s.trim().to_ascii_lowercase());

    let want = |group: &str| -> bool {
        match cat_norm.as_deref() {
            None | Some("all") => true,
            Some(c) => group == c || group.starts_with(c) || c.starts_with(group),
        }
    };

    let mut out = String::new();
    out.push_str("Video Cortex Capability Catalog\n");
    out.push_str("===============================\n");
    out.push_str("Tip: run `video-cortex catalog --json` for machine-readable agent introspection,\n");
    out.push_str("     or `video-cortex preview-looks --ir <film.json> --out /var/tmp/looks.png` for a visual specimen sheet.\n\n");

    if want("looks") {
        let matched: Vec<&LookPresetMeta> = cat
            .looks
            .iter()
            .filter(|l| {
                q.as_deref().is_none_or(|needle| {
                    l.id.contains(needle)
                        || l.name.to_ascii_lowercase().contains(needle)
                        || l.summary.to_ascii_lowercase().contains(needle)
                        || l.recommended_for.to_ascii_lowercase().contains(needle)
                        || l.mood_tags.iter().any(|t| t.contains(needle))
                })
            })
            .collect();
        if !matched.is_empty() {
            out.push_str(&format!("## Curated Look Presets ({})\n", matched.len()));
            for l in matched {
                out.push_str(&format!(
                    "  - {:<24} [{}] {}\n    Best for: {}\n",
                    l.id, l.category, l.summary, l.recommended_for
                ));
            }
            out.push('\n');
        }
    }

    let mut write_group = |title: &str, key: &str, items: &[CatalogItem]| {
        if !want(key) {
            return;
        }
        let matched: Vec<&CatalogItem> = items
            .iter()
            .filter(|it| {
                q.as_deref().is_none_or(|needle| {
                    it.id.contains(needle)
                        || it.name.to_ascii_lowercase().contains(needle)
                        || it.summary.to_ascii_lowercase().contains(needle)
                        || it.recommended_for.to_ascii_lowercase().contains(needle)
                        || it.tags.iter().any(|t| t.contains(needle))
                })
            })
            .collect();
        if matched.is_empty() {
            return;
        }
        out.push_str(&format!("## {title} ({})\n", matched.len()));
        for it in matched {
            let extra = match (it.default_overlap_frames, it.auto_sfx) {
                (Some(ov), Some(sfx)) => format!(" [overlap ~{ov}f | auto-SFX: {sfx}]"),
                (Some(ov), None) => format!(" [overlap ~{ov}f]"),
                _ => String::new(),
            };
            out.push_str(&format!(
                "  - {:<24} {}{}\n    Best for: {}\n    IR: {}\n",
                it.id, it.summary, extra, it.recommended_for, it.dsl_snippet
            ));
        }
        out.push('\n');
    };

    write_group("GPU Video Transitions", "transitions", &cat.transitions);
    write_group("Cinema Audio Transition DSP", "audio", &cat.audio_transitions);
    write_group("Vizvim Photochemical Film Stocks", "stocks", &cat.film_stocks);
    write_group("Physical Film Gauges", "gauges", &cat.film_gauges);
    write_group("Display Tone Mappers", "tone_mappers", &cat.tone_mappers);
    write_group("525-Line NTSC Broadcast & Tape Formats", "video_formats", &cat.video_formats);
    write_group("Vizvim Codex Editorial Styles", "editorial", &cat.editorial_styles);
    write_group("Cinema Aspect Ratio Mattes", "mattes", &cat.aspect_mattes);
    write_group("Procedural & Modal Foley SFX", "sfx", &cat.sfx);

    out
}

/// Render a live GPU Look Specimen Contact Sheet PNG comparing multiple Look Presets on an actual frame
/// from a Scene or Film IR, so both humans and vision-enabled agents can pick the right look visually.
#[allow(clippy::too_many_arguments)]
pub fn render_look_specimen_sheet(
    scene: &SceneIr,
    assets: &mut AssetLibrary,
    frame_idx: u32,
    look_ids: Option<&[String]>,
    tile_width: u32,
    out_png: &Path,
    aa_config: AaConfig,
) -> Result<(usize, u32, u32)> {
    let presets = builtin_look_presets();
    let selected: Vec<String> = match look_ids {
        Some(list) if !list.is_empty() => list.to_vec(),
        _ => {
            let mut ids = vec!["original".to_string()];
            for p in &presets {
                ids.push(p.id.to_string());
            }
            ids
        }
    };

    let tw = tile_width.clamp(180, 720);
    let th = (((tw as f64) * (scene.canvas.height as f64) / (scene.canvas.width.max(1) as f64)).round()
        as u32)
        .max(120);

    // Render at exact tile resolution by scaling canvas slightly or rendering at full res and downsampling?
    // Rendering at full res and resizing preserves exact layout/fonts/aspect!
    let full_w = scene.canvas.width;
    let full_h = scene.canvas.height;
    let fps = scene.canvas.fps.max(1) as f64;
    let clamped_f = frame_idx.min(scene.canvas.duration_frames.saturating_sub(1));

    let mut gpu = HeadlessGpu::new(full_w, full_h, aa_config)?;
    let mut fonts = FontLibrary::new(scene.fonts.clone());
    let mut backdrop_cache = StaticBackdropCache::new();
    let mut vello_scene = Scene::new();
    let base_color = append_frame_scene_with_assets(
        scene,
        &mut fonts,
        Some(assets),
        clamped_f,
        &mut vello_scene,
        Some("look_specimen"),
        Some(&mut backdrop_cache),
        1.0,
        None,
    )?;

    let mut rgba_buf = vec![0u8; (full_w as usize) * (full_h as usize) * 4];
    let mut tiles: Vec<(String, ImageBuffer<Rgba<u8>, Vec<u8>>)> = Vec::with_capacity(selected.len());

    for look_id in &selected {
        let grade_cfg = if look_id.eq_ignore_ascii_case("original") || look_id.eq_ignore_ascii_case("none") {
            None
        } else {
            Some(CinemaGradeConfig {
                look: Some(look_id.clone()),
                ..Default::default()
            })
        };

        let sub = CinemaSliceSubmission {
            vello_scene: &vello_scene,
            base_color,
            cinema: scene.cinema.as_ref(),
            shader: scene.shader.as_ref(),
            grade: grade_cfg.as_ref(),
            local_frame: clamped_f,
            fps,
            slice_alpha: 1.0,
            clip_x_norm: None,
            transition: TransitionKind::Cut,
            transition_progress: 0.0,
        };
        gpu.submit_cinema_slices(0, &[sub], assets)?;
        gpu.readback_frame(0, &mut rgba_buf)?;

        let full_img = ImageBuffer::<Rgba<u8>, Vec<u8>>::from_raw(full_w, full_h, rgba_buf.clone())
            .context("Failed constructing specimen RGBA buffer")?;
        let resized = imageops::resize(&full_img, tw, th, imageops::FilterType::Triangle);
        tiles.push((look_id.clone(), resized));
    }

    if tiles.is_empty() {
        bail!("No looks selected for preview-looks specimen sheet");
    }

    let cols = if tiles.len() <= 4 { tiles.len() as u32 } else { 4 };
    let rows = (tiles.len() as u32).div_ceil(cols);
    let pad = 16u32;
    let label_h = 28u32;
    let sheet_w = pad + cols * (tw + pad);
    let sheet_h = pad + rows * (th + label_h + pad);

    let mut sheet = ImageBuffer::from_pixel(sheet_w, sheet_h, Rgba([22, 23, 27, 255]));
    for (idx, (label, tile)) in tiles.iter().enumerate() {
        let c = (idx as u32) % cols;
        let r = (idx as u32) / cols;
        let ox = pad + c * (tw + pad);
        let oy = pad + r * (th + label_h + pad);
        imageops::overlay(&mut sheet, tile, ox as i64, oy as i64);
        // Subtle footer strip under each tile with crisp bitmap ASCII label
        for py in (oy + th)..(oy + th + label_h).min(sheet_h) {
            for px in ox..(ox + tw).min(sheet_w) {
                sheet.put_pixel(px, py, Rgba([32, 34, 40, 255]));
            }
        }
        draw_mini_label(&mut sheet, ox + 8, oy + th + 9, label, Rgba([238, 236, 228, 255]));
    }

    if let Some(parent) = out_png.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent)?;
    }
    sheet
        .save(out_png)
        .with_context(|| format!("Failed saving look specimen sheet to {}", out_png.display()))?;

    Ok((tiles.len(), sheet_w, sheet_h))
}

/// Extract a representative `SceneIr` from a `FilmIr` (by optional scene index) for look specimen previews.
pub fn pick_film_scene_for_preview(film: &FilmIr, scene_index: usize) -> Result<&SceneIr> {
    film.scenes
        .get(scene_index)
        .map(|e| &e.scene)
        .with_context(|| {
            format!(
                "scene_index {scene_index} out of range (film has {} scenes)",
                film.scenes.len()
            )
        })
}

/// Build a temporary 1-frame 2D `SceneIr` wrapping a raw reference photo (`PNG`/`JPEG`/`WebP`)
/// so `video-cortex preview-looks --image <photo>` renders GPU Vizvim Film & AgX specimens
/// directly on Moodboard reference imagery without needing a `FilmIr` first!
pub fn render_look_specimen_from_image(
    image_path: &Path,
    look_ids: Option<&[String]>,
    tile_width: u32,
    out_png: &Path,
    aa_config: AaConfig,
) -> Result<(usize, u32, u32)> {
    use crate::ir::{
        AnimValue, CanvasConfig, ColorTrack, Dim, ImageFit, LayoutStyle, Node, NodeKind,
        TransformSpec,
    };
    use std::collections::{BTreeMap, HashMap};

    let img_bytes = std::fs::read(image_path)
        .with_context(|| format!("Failed reading reference image {}", image_path.display()))?;
    let decoded = image::load_from_memory(&img_bytes)
        .with_context(|| format!("Failed decoding reference image {}", image_path.display()))?;
    let (iw, ih) = (decoded.width().max(1), decoded.height().max(1));
    // Clamp canvas to max 960px on long side for fast, crisp GPU specimen generation
    let scale = (960.0 / (iw.max(ih) as f64)).min(1.0);
    let cw = ((iw as f64 * scale).round() as u32).max(160);
    let ch = ((ih as f64 * scale).round() as u32).max(120);

    let mut embedded = BTreeMap::new();
    embedded.insert("moodboard_hero".to_string(), img_bytes);
    let mut assets = AssetLibrary::new(embedded, image_path.parent().map(|p| p.to_path_buf()), true);

    let scene = SceneIr {
        version: 1,
        canvas: CanvasConfig {
            width: cw,
            height: ch,
            fps: 30,
            duration_frames: 1,
            bg_color: ColorTrack::Static("#0E0E10".to_string()),
        },
        fonts: HashMap::new(),
        meta: None,
        cinema: None,
        shader: None,
        grade: None,
        backdrops: Vec::new(),
        nodes: vec![Node {
            id: Some("hero_ref".to_string()),
            style: LayoutStyle {
                width: Some(Dim::Px(cw as f32)),
                height: Some(Dim::Px(ch as f32)),
                ..LayoutStyle::default()
            },
            transform: TransformSpec::default(),
            opacity: AnimValue::Constant(1.0),
            visible_range: None,
            clip_overflow: false,
            kind: NodeKind::Image {
                src: "asset://moodboard_hero".to_string(),
                fit: ImageFit::Cover,
                border_radius: 0.0,
                stroke: None,
                stroke_width: 0.0,
                shadow: None,
                crop_x: AnimValue::Constant(0.5),
                crop_y: AnimValue::Constant(0.5),
                zoom: AnimValue::Constant(1.0),
                polaroid: false,
                caption: None,
                sepia: AnimValue::Constant(0.0),
                video_start_sec: 0.0,
                video_speed: 1.0,
                video_loop: true,
            },
        }],
    };
    render_look_specimen_sheet(&scene, &mut assets, 0, look_ids, tile_width, out_png, aa_config)
}

/// Tiny 5x7 crisp bitmap label renderer for zero-dependency contact sheet captions.
fn draw_mini_label(img: &mut ImageBuffer<Rgba<u8>, Vec<u8>>, x0: u32, y0: u32, text: &str, col: Rgba<u8>) {
    let mut cx = x0;
    let w = img.width();
    let h = img.height();
    for ch in text.chars() {
        let glyph = glyph_5x7(ch.to_ascii_uppercase());
        for (ry, row_bits) in glyph.iter().enumerate() {
            for rx in 0..5u32 {
                if (row_bits >> (4 - rx)) & 1 == 1 {
                    let px = cx + rx;
                    let py = y0 + (ry as u32);
                    if px < w && py < h {
                        img.put_pixel(px, py, col);
                    }
                }
            }
        }
        cx += 7;
        if cx + 6 >= w {
            break;
        }
    }
}

fn glyph_5x7(ch: char) -> [u8; 7] {
    match ch {
        'A' => [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        'B' => [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E],
        'C' => [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E],
        'D' => [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C],
        'E' => [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F],
        'F' => [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10],
        'G' => [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F],
        'H' => [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11],
        'I' => [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E],
        'J' => [0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0C],
        'K' => [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11],
        'L' => [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F],
        'M' => [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11],
        'N' => [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11],
        'O' => [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
        'P' => [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10],
        'Q' => [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D],
        'R' => [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11],
        'S' => [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E],
        'T' => [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04],
        'U' => [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E],
        'V' => [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04],
        'W' => [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11],
        'X' => [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11],
        'Y' => [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04],
        'Z' => [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F],
        '0' => [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E],
        '1' => [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E],
        '2' => [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F],
        '3' => [0x1E, 0x01, 0x01, 0x0E, 0x01, 0x01, 0x1E],
        '4' => [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02],
        '5' => [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E],
        '6' => [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E],
        '7' => [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08],
        '8' => [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E],
        '9' => [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C],
        '_' => [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F],
        '-' => [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00],
        ':' => [0x00, 0x04, 0x04, 0x00, 0x04, 0x04, 0x00],
        '/' => [0x01, 0x02, 0x02, 0x04, 0x08, 0x08, 0x10],
        _ => [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_covers_every_transition_and_look() {
        let cat = build_engine_catalog();
        assert_eq!(cat.looks.len(), 16);
        assert_eq!(cat.film_stocks.len(), 11);
        assert_eq!(cat.transitions.len(), TransitionKind::all().len());
        let json = serde_json::to_string(&cat).expect("catalog must serialize to JSON");
        assert!(json.contains("kodak_500t"));
        assert!(json.contains("whip_pan_left"));
        assert!(json.contains("reverse_reverb"));
    }

    #[test]
    fn catalog_ids_deserialize_into_exact_rust_enums() {
        use crate::grade::{
            AspectMatte, EditorialStyle, FilmGauge, FilmStock, ToneMapper, VideoFormat,
            resolve_grade,
        };
        let cat = build_engine_catalog();
        for l in &cat.looks {
            let cfg = CinemaGradeConfig {
                look: Some(l.id.to_string()),
                ..Default::default()
            };
            resolve_grade(&cfg).unwrap_or_else(|e| panic!("look `{}` failed: {e}", l.id));
        }
        for s in &cat.film_stocks {
            let parsed: FilmStock = serde_json::from_str(&format!("\"{}\"", s.id))
                .unwrap_or_else(|e| panic!("film_stock `{}` serde mismatch: {e}", s.id));
            assert_eq!(parsed.as_str(), s.id);
        }
        for g in &cat.film_gauges {
            let parsed: FilmGauge = serde_json::from_str(&format!("\"{}\"", g.id))
                .unwrap_or_else(|e| panic!("film_gauge `{}` serde mismatch: {e}", g.id));
            assert_eq!(parsed.as_str(), g.id);
        }
        for tm in &cat.tone_mappers {
            let parsed: ToneMapper = serde_json::from_str(&format!("\"{}\"", tm.id))
                .unwrap_or_else(|e| panic!("tone_mapper `{}` serde mismatch: {e}", tm.id));
            assert_eq!(parsed.as_str(), tm.id);
        }
        for vf in &cat.video_formats {
            let parsed: VideoFormat = serde_json::from_str(&format!("\"{}\"", vf.id))
                .unwrap_or_else(|e| panic!("video_format `{}` serde mismatch: {e}", vf.id));
            assert_eq!(parsed.as_str(), vf.id);
        }
        for es in &cat.editorial_styles {
            let parsed: EditorialStyle = serde_json::from_str(&format!("\"{}\"", es.id))
                .unwrap_or_else(|e| panic!("editorial_style `{}` serde mismatch: {e}", es.id));
            assert_eq!(parsed.as_str(), es.id);
        }
        for am in &cat.aspect_mattes {
            let parsed: AspectMatte = serde_json::from_str(&format!("\"{}\"", am.id))
                .unwrap_or_else(|e| panic!("aspect_matte `{}` serde mismatch: {e}", am.id));
            assert_eq!(parsed.as_str(), am.id);
        }
        for tr in &cat.transitions {
            let parsed: TransitionKind = serde_json::from_str(&format!("\"{}\"", tr.id))
                .unwrap_or_else(|e| panic!("transition `{}` serde mismatch: {e}", tr.id));
            assert_eq!(parsed.as_str(), tr.id);
        }
    }

    #[test]
    fn human_catalog_filter_and_search() {
        let cat = build_engine_catalog();
        let text = format_catalog_human(&cat, Some("looks"), Some("barry"));
        assert!(text.contains("barry_lyndon"));
        assert!(!text.contains("vhs_98"));
    }
}
