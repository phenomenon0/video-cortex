//! True Cinematic Color Grading, Vizvim Photochemical Film Emulation,
//! AgX / OpenDRT / ACES Display Transforms, ASC CDL, Split Toning,
//! Optical & Analog Post-FX, Editorial Codex Shaders, and Tetrahedral `.cube` 3D LUTs.

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};

/// Display rendering transform applied to scene-referred linear HDR light.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ToneMapper {
    /// Narkowicz ACES filmic curve (default for legacy IR backward compatibility).
    #[default]
    Aces,
    /// Troy Sobotka analytical AgX (inset -> log2 -> sigmoidal shoulder -> outset):
    /// natural highlight desaturation without ACES neon/magenta skew.
    Agx,
    /// Jed Smith OpenDRT-inspired chroma-compressing display transform with clean skin & highlight roll-off.
    OpenDrt,
    /// Linear sRGB passthrough (clamped).
    Linear,
}

impl ToneMapper {
    pub fn gpu_id(self) -> u32 {
        match self {
            Self::Aces => 0,
            Self::Agx => 1,
            Self::OpenDrt => 2,
            Self::Linear => 3,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Aces => "aces",
            Self::Agx => "agx",
            Self::OpenDrt => "open_drt",
            Self::Linear => "linear",
        }
    }
}

/// 11 photochemical film stocks ported directly from Vizvim's Kodak datasheet H&D models.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FilmStock {
    #[default]
    None,
    /// Kodak Vision3 500T negative -> Kodak 2383 print with DIR couplers & LAD printer lights.
    #[serde(rename = "kodak_500t", alias = "kodak500_t", alias = "500t")]
    Kodak500T,
    /// Kodak Vision3 250D daylight negative -> Kodak 2383 print.
    #[serde(rename = "kodak_250d", alias = "kodak250_d", alias = "250d")]
    Kodak250D,
    /// Eastman 5254 (1968-77 100T) cinema negative -> 2383 print.
    #[serde(rename = "eastman_5254", alias = "eastman5254", alias = "5254")]
    Eastman5254,
    /// Panchromatic B&W cinema print (Noir).
    BwPanNoir,
    /// Orthochromatic B&W vintage emulsion (dark lips, bright blue skies).
    BwOrtho,
    /// Kodak Ektachrome E100 transparency reversal S-curve.
    #[serde(rename = "ektachrome_100", alias = "ektachrome100", alias = "ektachrome")]
    Ektachrome100,
    /// Kodak Aerochrome false-color infrared reversal.
    #[serde(rename = "aerochrome_ir", alias = "aerochrome")]
    AerochromeIr,
    /// 1930s Two-Strip Technicolor cyan/orange bipack dye print.
    TwoStrip,
    /// Archival faded 2383 print with differential CMY dye loss & base stain.
    FadedArchival,
    /// Silver retention / bleach bypass (`D' = D + r*rho*mean(D)`).
    BleachBypass,
    /// Agfachrome-style slide reversal (cyan shadows, creamy warm highlights, muted reds).
    Agfachrome,
}

impl FilmStock {
    pub fn gpu_id(self) -> u32 {
        match self {
            Self::None => 0,
            Self::Kodak500T => 1,
            Self::Kodak250D => 2,
            Self::Eastman5254 => 3,
            Self::BwPanNoir => 4,
            Self::BwOrtho => 5,
            Self::Ektachrome100 => 6,
            Self::AerochromeIr => 7,
            Self::TwoStrip => 8,
            Self::FadedArchival => 9,
            Self::BleachBypass => 10,
            Self::Agfachrome => 11,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Kodak500T => "kodak_500t",
            Self::Kodak250D => "kodak_250d",
            Self::Eastman5254 => "eastman_5254",
            Self::BwPanNoir => "bw_pan_noir",
            Self::BwOrtho => "bw_ortho",
            Self::Ektachrome100 => "ektachrome_100",
            Self::AerochromeIr => "aerochrome_ir",
            Self::TwoStrip => "two_strip",
            Self::FadedArchival => "faded_archival",
            Self::BleachBypass => "bleach_bypass",
            Self::Agfachrome => "agfachrome",
        }
    }

    /// Stock default halation presence multiplier (ported from Vizvim `FILM_HALO`).
    pub fn default_halo_mul(self) -> f32 {
        match self {
            Self::None => 1.0,
            Self::Kodak500T => 1.4,
            Self::Kodak250D => 0.6,
            Self::Eastman5254 => 1.0,
            Self::BwPanNoir => 0.8,
            Self::BwOrtho => 0.6,
            Self::Ektachrome100 => 0.8,
            Self::AerochromeIr => 0.6,
            Self::TwoStrip => 0.8,
            Self::FadedArchival => 1.0,
            Self::BleachBypass => 1.0,
            Self::Agfachrome => 0.8,
        }
    }

    /// Stock default grain multiplier (ported from Vizvim `FILM_GRAIN`).
    pub fn default_grain_mul(self) -> f32 {
        match self {
            Self::None => 1.0,
            Self::Kodak500T => 1.3,
            Self::Kodak250D => 0.8,
            Self::Eastman5254 => 1.2,
            Self::BwPanNoir => 1.0,
            Self::BwOrtho => 1.2,
            Self::Ektachrome100 => 0.6,
            Self::AerochromeIr => 1.0,
            Self::TwoStrip => 0.8,
            Self::FadedArchival => 1.2,
            Self::BleachBypass => 1.2,
            Self::Agfachrome => 0.8,
        }
    }
}

/// Physical film gate short-side gauge in micrometers (Vizvim `GAUGE_SHORT_UM`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FilmGauge {
    Super8,
    Mm16,
    #[default]
    Super35,
    Mm65,
}

impl FilmGauge {
    pub fn short_side_um(self) -> f32 {
        match self {
            Self::Super8 => 4010.0,
            Self::Mm16 => 7490.0,
            Self::Super35 => 18660.0,
            Self::Mm65 => 23010.0,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Super8 => "super8",
            Self::Mm16 => "mm16",
            Self::Super35 => "super35",
            Self::Mm65 => "mm65",
        }
    }
}

/// 525-line NTSC broadcast & consumer tape emulation formats (ported from Vizvim `fx_video`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VideoFormat {
    #[default]
    None,
    Vhs,
    Hi8,
    MiniDv,
    Betacam,
    #[serde(rename = "tube_70s", alias = "tube70s")]
    Tube70s,
}

impl VideoFormat {
    pub fn gpu_id(self) -> u32 {
        match self {
            Self::None => 0,
            Self::Vhs => 1,
            Self::Hi8 => 2,
            Self::MiniDv => 3,
            Self::Betacam => 4,
            Self::Tube70s => 5,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Vhs => "vhs",
            Self::Hi8 => "hi8",
            Self::MiniDv => "mini_dv",
            Self::Betacam => "betacam",
            Self::Tube70s => "tube_70s",
        }
    }
}

/// Editorial / illustrative documentary look passes ported from Vizvim `30_codex.wgsl`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EditorialStyle {
    #[default]
    None,
    /// Raking key-light height-field relighting & umber tenebrism shadows.
    Chiaroscuro,
    /// Edge-dissolving Leonardo atmospheric veil & warm varnish glaze.
    Sfumato,
    /// Hand-drawn contour-following ink hatching + paper fibre + 8 fps boil.
    CodexInk,
    /// Engraving line-screen + indigo/paper print + selective vermillion accent hue.
    BanknoteEngraving,
}

impl EditorialStyle {
    pub fn gpu_id(self) -> u32 {
        match self {
            Self::None => 0,
            Self::Chiaroscuro => 1,
            Self::Sfumato => 2,
            Self::CodexInk => 3,
            Self::BanknoteEngraving => 4,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Chiaroscuro => "chiaroscuro",
            Self::Sfumato => "sfumato",
            Self::CodexInk => "codex_ink",
            Self::BanknoteEngraving => "banknote_engraving",
        }
    }
}

/// Optional theatrical letterbox / pillarbox matte.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AspectMatte {
    #[default]
    None,
    /// 1.85:1 theatrical flat widescreen.
    #[serde(rename = "widescreen_185", alias = "widescreen185", alias = "1.85")]
    Widescreen185,
    /// 2.39:1 anamorphic cinemascope.
    #[serde(rename = "scope_239", alias = "scope239", alias = "2.39")]
    Scope239,
    /// 1.37:1 Academy archival ratio.
    #[serde(rename = "academy_137", alias = "academy137", alias = "1.37")]
    Academy137,
    /// 1:1 square frame matte.
    #[serde(rename = "square_11", alias = "square11", alias = "1:1")]
    Square11,
}

impl AspectMatte {
    pub fn target_aspect(self) -> f32 {
        match self {
            Self::None => 0.0,
            Self::Widescreen185 => 1.85,
            Self::Scope239 => 2.39,
            Self::Academy137 => 1.37,
            Self::Square11 => 1.0,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Widescreen185 => "widescreen_185",
            Self::Scope239 => "scope_239",
            Self::Academy137 => "academy_137",
            Self::Square11 => "square_11",
        }
    }
}

/// Declarative Cinema Grade & Vizvim Film configuration attachable at Film, Scene, or PostFX level.
/// Every field is optional so a single `look: "kodak_500t"` expands cleanly and any explicit knob overrides it.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct CinemaGradeConfig {
    /// Named curated look preset (run `video-cortex catalog --category looks` to inspect all 16).
    #[serde(default)]
    pub look: Option<String>,
    #[serde(default)]
    pub tone_mapper: Option<ToneMapper>,
    #[serde(default)]
    pub film_stock: Option<FilmStock>,
    /// Blend strength of the photochemical film stock curve `[0.0, 1.0]`.
    #[serde(default)]
    pub stock_amount: Option<f32>,
    #[serde(default)]
    pub film_gauge: Option<FilmGauge>,

    /// Exposure shift in photographic stops (`0.0` = neutral, `+1.0` = 2x light).
    #[serde(default)]
    pub exposure_ev: Option<f32>,
    /// Contrast multiplier (`1.0` = neutral).
    #[serde(default)]
    pub contrast: Option<f32>,
    /// Global saturation multiplier (`1.0` = neutral, `0.0` = monochrome).
    #[serde(default)]
    pub saturation: Option<f32>,
    /// Skin-safe vibrance boost `[-1.0, 1.0]` (boosts muted hues without clipping saturated skin).
    #[serde(default)]
    pub vibrance: Option<f32>,
    /// Color temperature / printer-light warmth `[-1.0, 1.0]`.
    #[serde(default)]
    pub warmth: Option<f32>,
    /// Green-magenta tint shift `[-1.0, 1.0]`.
    #[serde(default)]
    pub tint: Option<f32>,

    /// ASC CDL Offset / Lift added to shadows `[-0.25, 0.25]` per RGB channel.
    #[serde(default)]
    pub lift: Option<[f32; 3]>,
    /// ASC CDL Power / Gamma midtone multiplier `[0.5, 2.0]` per RGB channel (`1.0` = neutral).
    #[serde(default)]
    pub gamma: Option<[f32; 3]>,
    /// ASC CDL Slope / Gain highlight multiplier `[0.5, 2.0]` per RGB channel (`1.0` = neutral).
    #[serde(default)]
    pub gain: Option<[f32; 3]>,

    /// Split-tone shadow tint RGB (`[0, 0, 0]` = off; e.g. `[-0.04, 0.02, 0.06]` for cinema teal).
    #[serde(default)]
    pub shadow_tint: Option<[f32; 3]>,
    /// Split-tone highlight tint RGB (`[0, 0, 0]` = off; e.g. `[0.06, 0.02, -0.04]` for warm amber).
    #[serde(default)]
    pub highlight_tint: Option<[f32; 3]>,
    /// Split-tone luminance balance pivot `[0.1, 0.9]` (default `0.5`).
    #[serde(default)]
    pub split_balance: Option<f32>,

    /// Physical red-layer film halation transfer strength `[0.0, 2.0]`.
    #[serde(default)]
    pub halation: Option<f32>,
    /// Halation spread multiplier (`1.0` = 65 µm film-base scatter).
    #[serde(default)]
    pub halation_spread: Option<f32>,
    /// Black Pro-Mist / Glimmerglass optical highlight diffusion `[0.0, 1.0]`.
    #[serde(default)]
    pub diffusion: Option<f32>,
    /// Gated horizontal anamorphic lens streak & ghosts `[0.0, 1.0]`.
    #[serde(default)]
    pub anamorphic_flare: Option<f32>,
    /// Anamorphic flare tint RGB (default cool cinema blue `[0.75, 0.90, 1.25]`).
    #[serde(default)]
    pub anamorphic_tint: Option<[f32; 3]>,
    /// Organic edge light leak exposure `[0.0, 1.0]`.
    #[serde(default)]
    pub light_leak: Option<f32>,
    /// Edge origin for light leak: `0=Left, 1=Right, 2=Top, 3=Bottom, 4=Corner`.
    #[serde(default)]
    pub light_leak_origin: Option<u32>,

    /// Vizvim 24 fps Kodak RMS dye-cloud grain multiplier `[0.0, 2.0]`.
    #[serde(default)]
    pub grain: Option<f32>,
    /// Dye-cloud color vs monochrome grain coupling `[0.0, 1.0]` (`0.0` = full chroma, `1.0` = mono).
    #[serde(default)]
    pub grain_mono: Option<f32>,
    /// Ornstein-Uhlenbeck physical film gate weave `[0.0, 1.0]`.
    #[serde(default)]
    pub gate_weave: Option<f32>,
    /// Projector lamp micro-flicker `[0.0, 1.0]`.
    #[serde(default)]
    pub lamp_flicker: Option<f32>,
    /// Archival print age (dust, fibres, edge tramline scratches) `[0.0, 1.0]`.
    #[serde(default)]
    pub film_age: Option<f32>,
    /// Natural `cos^4` optical lens vignette `[0.0, 1.0]`.
    #[serde(default)]
    pub vignette: Option<f32>,
    /// Radial lens chromatic aberration `[0.0, 1.0]`.
    #[serde(default)]
    pub chromatic_aberration: Option<f32>,

    /// 525-line NTSC broadcast/tape emulation format.
    #[serde(default)]
    pub video_format: Option<VideoFormat>,
    /// Tape/broadcast emulation strength `[0.0, 1.0]`.
    #[serde(default)]
    pub video_amount: Option<f32>,

    /// Vizvim Codex editorial look (`chiaroscuro`, `sfumato`, `codex_ink`, `banknote_engraving`).
    #[serde(default)]
    pub editorial_style: Option<EditorialStyle>,
    /// Editorial shader blend amount `[0.0, 1.0]`.
    #[serde(default)]
    pub editorial_amount: Option<f32>,

    /// Path or `asset://name.cube` URI to a 3D Adobe `.cube` LUT (sampled via tetrahedral interpolation).
    #[serde(default)]
    pub lut_path: Option<String>,
    /// Blend strength of the `.cube` 3D LUT `[0.0, 1.0]` (default `1.0` when `lut_path` is set).
    #[serde(default)]
    pub lut_intensity: Option<f32>,

    /// Optional cinema letterbox/pillarbox aspect matte.
    #[serde(default)]
    pub aspect_matte: Option<AspectMatte>,

    /// When `true`, Vello 2D artwork/titles are composited *before* film stock, LUT, grain, and VHS
    /// so archival typography & illustrations inherit the complete film look.
    /// Default `false` keeps crisp modern UI/subtitles on top (still receiving subtle film grain).
    #[serde(default)]
    pub grade_vello_overlay: Option<bool>,
}

impl CinemaGradeConfig {
    /// Returns true if any grading, film stock, LUT, video format, editorial look, or matte is active.
    pub fn is_active(&self) -> bool {
        self.look.is_some()
            || self.tone_mapper.is_some()
            || self.film_stock.is_some_and(|s| s != FilmStock::None)
            || self.video_format.is_some_and(|v| v != VideoFormat::None)
            || self.editorial_style.is_some_and(|e| e != EditorialStyle::None)
            || self.lut_path.as_deref().is_some_and(|p| !p.is_empty())
            || self.aspect_matte.is_some_and(|m| m != AspectMatte::None)
            || self.halation.is_some_and(|v| v > 0.001)
            || self.diffusion.is_some_and(|v| v > 0.001)
            || self.anamorphic_flare.is_some_and(|v| v > 0.001)
            || self.light_leak.is_some_and(|v| v > 0.001)
            || self.grain.is_some_and(|v| v > 0.001)
            || self.gate_weave.is_some_and(|v| v > 0.001)
            || self.film_age.is_some_and(|v| v > 0.001)
            || self.vignette.is_some_and(|v| v > 0.001)
            || self.exposure_ev.is_some_and(|v| v.abs() > 0.001)
            || self.contrast.is_some_and(|v| (v - 1.0).abs() > 0.001)
            || self.saturation.is_some_and(|v| (v - 1.0).abs() > 0.001)
            || self.vibrance.is_some_and(|v| v.abs() > 0.001)
            || self.warmth.is_some_and(|v| v.abs() > 0.001)
            || self.tint.is_some_and(|v| v.abs() > 0.001)
            || self.lift.is_some()
            || self.gamma.is_some()
            || self.gain.is_some()
            || self.shadow_tint.is_some()
            || self.highlight_tint.is_some()
    }

    /// Merge `overlay` on top of `self` (used for Scene grade overriding Film grade).
    pub fn merged_with(&self, overlay: &CinemaGradeConfig) -> CinemaGradeConfig {
        let mut out = if overlay.look.is_some() {
            // A new explicit `look` on the child resets base preset identity before applying child fields.
            CinemaGradeConfig {
                look: overlay.look.clone(),
                ..Default::default()
            }
        } else {
            self.clone()
        };
        macro_rules! take_opt {
            ($f:ident) => {
                if overlay.$f.is_some() {
                    out.$f = overlay.$f.clone();
                }
            };
        }
        take_opt!(tone_mapper);
        take_opt!(film_stock);
        take_opt!(stock_amount);
        take_opt!(film_gauge);
        take_opt!(exposure_ev);
        take_opt!(contrast);
        take_opt!(saturation);
        take_opt!(vibrance);
        take_opt!(warmth);
        take_opt!(tint);
        take_opt!(lift);
        take_opt!(gamma);
        take_opt!(gain);
        take_opt!(shadow_tint);
        take_opt!(highlight_tint);
        take_opt!(split_balance);
        take_opt!(halation);
        take_opt!(halation_spread);
        take_opt!(diffusion);
        take_opt!(anamorphic_flare);
        take_opt!(anamorphic_tint);
        take_opt!(light_leak);
        take_opt!(light_leak_origin);
        take_opt!(grain);
        take_opt!(grain_mono);
        take_opt!(gate_weave);
        take_opt!(lamp_flicker);
        take_opt!(film_age);
        take_opt!(vignette);
        take_opt!(chromatic_aberration);
        take_opt!(video_format);
        take_opt!(video_amount);
        take_opt!(editorial_style);
        take_opt!(editorial_amount);
        take_opt!(lut_path);
        take_opt!(lut_intensity);
        take_opt!(aspect_matte);
        take_opt!(grade_vello_overlay);
        out
    }
}

/// Fully resolved, GPU-ready grading parameters (all preset defaults expanded).
#[derive(Debug, Clone)]
pub struct ResolvedGrade {
    pub look_id: Option<String>,
    pub tone_mapper: ToneMapper,
    pub film_stock: FilmStock,
    pub stock_amount: f32,
    pub film_gauge: FilmGauge,
    pub exposure_ev: f32,
    pub contrast: f32,
    pub saturation: f32,
    pub vibrance: f32,
    pub warmth: f32,
    pub tint: f32,
    pub lift: [f32; 3],
    pub gamma: [f32; 3],
    pub gain: [f32; 3],
    pub shadow_tint: [f32; 3],
    pub highlight_tint: [f32; 3],
    pub split_balance: f32,
    pub halation: f32,
    pub halation_spread: f32,
    pub diffusion: f32,
    pub anamorphic_flare: f32,
    pub anamorphic_tint: [f32; 3],
    pub light_leak: f32,
    pub light_leak_origin: u32,
    pub grain: f32,
    pub grain_mono: f32,
    pub gate_weave: f32,
    pub lamp_flicker: f32,
    pub film_age: f32,
    pub vignette: f32,
    pub chromatic_aberration: f32,
    pub video_format: VideoFormat,
    pub video_amount: f32,
    pub editorial_style: EditorialStyle,
    pub editorial_amount: f32,
    pub lut_path: Option<String>,
    pub lut_intensity: f32,
    pub aspect_matte: AspectMatte,
    pub grade_vello_overlay: bool,
}

impl Default for ResolvedGrade {
    fn default() -> Self {
        Self {
            look_id: None,
            tone_mapper: ToneMapper::Aces,
            film_stock: FilmStock::None,
            stock_amount: 0.0,
            film_gauge: FilmGauge::Super35,
            exposure_ev: 0.0,
            contrast: 1.0,
            saturation: 1.0,
            vibrance: 0.0,
            warmth: 0.0,
            tint: 0.0,
            lift: [0.0, 0.0, 0.0],
            gamma: [1.0, 1.0, 1.0],
            gain: [1.0, 1.0, 1.0],
            shadow_tint: [0.0, 0.0, 0.0],
            highlight_tint: [0.0, 0.0, 0.0],
            split_balance: 0.5,
            halation: 0.0,
            halation_spread: 1.0,
            diffusion: 0.0,
            anamorphic_flare: 0.0,
            anamorphic_tint: [0.75, 0.90, 1.25],
            light_leak: 0.0,
            light_leak_origin: 0,
            grain: 0.0,
            grain_mono: 0.4,
            gate_weave: 0.0,
            lamp_flicker: 0.0,
            film_age: 0.0,
            vignette: 0.0,
            chromatic_aberration: 0.0,
            video_format: VideoFormat::None,
            video_amount: 0.0,
            editorial_style: EditorialStyle::None,
            editorial_amount: 0.0,
            lut_path: None,
            lut_intensity: 0.0,
            aspect_matte: AspectMatte::None,
            grade_vello_overlay: false,
        }
    }
}

/// Curated Look Preset descriptor (shared by runtime resolver, CLI `catalog`, and Storyboard UI).
#[derive(Debug, Clone, Serialize)]
pub struct LookPresetMeta {
    pub id: &'static str,
    pub name: &'static str,
    pub category: &'static str,
    pub summary: &'static str,
    pub recommended_for: &'static str,
    pub mood_tags: &'static [&'static str],
    pub config: CinemaGradeConfig,
}

/// All 16 built-in curated cinema & Vizvim film look presets.
pub fn builtin_look_presets() -> Vec<LookPresetMeta> {
    vec![
        LookPresetMeta {
            id: "agx_clean",
            name: "AgX Clean Cinema",
            category: "modern_drt",
            summary: "Troy Sobotka AgX highlight-desaturating display transform with clean shadows and gentle contrast.",
            recommended_for: "Modern technical explainers, crisp UI/3D hybrids, clean studio interviews.",
            mood_tags: &["clean", "modern", "neutral", "agx"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                contrast: Some(1.06),
                saturation: Some(1.04),
                vibrance: Some(0.12),
                vignette: Some(0.18),
                grain: Some(0.12),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "opendrt_doc",
            name: "OpenDRT Documentary",
            category: "modern_drt",
            summary: "Jed Smith OpenDRT-inspired roll-off with warm natural skin tones, soft Pro-Mist diffusion, and subtle teal/amber separation.",
            recommended_for: "Investigative documentaries, founder stories, contemporary non-fiction.",
            mood_tags: &["documentary", "natural", "opendrt", "modern"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::OpenDrt),
                contrast: Some(1.05),
                vibrance: Some(0.15),
                warmth: Some(0.06),
                shadow_tint: Some([-0.015, 0.005, 0.025]),
                highlight_tint: Some([0.025, 0.010, -0.015]),
                diffusion: Some(0.20),
                vignette: Some(0.24),
                grain: Some(0.18),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "kodak_500t",
            name: "Kodak Vision3 500T + 2383",
            category: "photochemical_film",
            summary: "Vizvim digitized Kodak Vision3 500T negative printed through Kodak 2383 with DIR couplers, tungsten warmth, and red-layer halation.",
            recommended_for: "Prestige night/interior documentaries, dramatic biographies, Ferrari/Lamborghini era stories.",
            mood_tags: &["kodak", "35mm", "tungsten", "halation", "prestige"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::Kodak500T),
                stock_amount: Some(0.92),
                film_gauge: Some(FilmGauge::Super35),
                warmth: Some(0.12),
                halation: Some(0.85),
                diffusion: Some(0.18),
                grain: Some(0.65),
                vignette: Some(0.28),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "kodak_250d",
            name: "Kodak Vision3 250D Daylight",
            category: "photochemical_film",
            summary: "Golden-hour daylight Vision3 250D negative through Kodak 2383 print with crisp midtones and subtle organic grain.",
            recommended_for: "Outdoor historical chapters, engineering triumphs, sunlit archival montages.",
            mood_tags: &["kodak", "daylight", "golden", "35mm"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::Kodak250D),
                stock_amount: Some(0.88),
                film_gauge: Some(FilmGauge::Super35),
                warmth: Some(0.16),
                halation: Some(0.45),
                grain: Some(0.48),
                vignette: Some(0.22),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "barry_lyndon",
            name: "Barry Lyndon (5254 Candlelight)",
            category: "photochemical_film",
            summary: "Eastman 5254 1970s negative + generous Black Pro-Mist optical diffusion + rich amber halation + gentle projector lamp flicker.",
            recommended_for: "Period dramas, classical/historical essays, moody candlelit portraits.",
            mood_tags: &["period", "candlelight", "painterly", "diffusion", "5254"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::Eastman5254),
                stock_amount: Some(0.95),
                film_gauge: Some(FilmGauge::Super35),
                warmth: Some(0.28),
                halation: Some(1.10),
                diffusion: Some(0.42),
                grain: Some(0.72),
                lamp_flicker: Some(0.28),
                vignette: Some(0.42),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "noir_35mm",
            name: "Noir 35mm Panchromatic",
            category: "photochemical_film",
            summary: "High-contrast panchromatic B&W negative print with crisp silver grain, deep obsidian shadows, and mono halation.",
            recommended_for: "Crime/investigative flashbacks, 1940s-60s newspaper archives, stark biographical beats.",
            mood_tags: &["bw", "noir", "archival", "high_contrast"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::BwPanNoir),
                stock_amount: Some(1.0),
                film_gauge: Some(FilmGauge::Super35),
                contrast: Some(1.16),
                halation: Some(0.75),
                grain: Some(0.82),
                grain_mono: Some(1.0),
                vignette: Some(0.44),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "archival_16mm",
            name: "Archival 16mm Documentary",
            category: "photochemical_film",
            summary: "16mm Eastman 5254 gauge with pronounced dye-cloud grain, subtle gate weave, dust/hair wear, and warm red-layer halation.",
            recommended_for: "1960s-70s archival footage integration, industrial factory floor sequences, vintage racing docs.",
            mood_tags: &["16mm", "archival", "vintage", "weave", "grain"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::Eastman5254),
                stock_amount: Some(0.92),
                film_gauge: Some(FilmGauge::Mm16),
                warmth: Some(0.18),
                halation: Some(0.95),
                grain: Some(0.95),
                gate_weave: Some(0.35),
                lamp_flicker: Some(0.25),
                film_age: Some(0.38),
                vignette: Some(0.36),
                grade_vello_overlay: Some(true),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "faded_70s",
            name: "Faded 1970s Print",
            category: "photochemical_film",
            summary: "Aged print with Vizvim differential cyan/magenta dye fade, warm base stain, 16mm grain, and subtle edge light leak.",
            recommended_for: "Memory sequences, nostalgic founder flashbacks, retro 70s editorial montages.",
            mood_tags: &["70s", "faded", "nostalgic", "light_leak"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::FadedArchival),
                stock_amount: Some(0.95),
                film_gauge: Some(FilmGauge::Mm16),
                warmth: Some(0.22),
                halation: Some(0.70),
                light_leak: Some(0.28),
                light_leak_origin: Some(0),
                grain: Some(0.85),
                film_age: Some(0.32),
                vignette: Some(0.32),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "bleach_bypass",
            name: "Bleach Bypass (Silver Retention)",
            category: "photochemical_film",
            summary: "Photochemical silver-retention print (`fx_silver`) — steely desaturated color, crushed ink blacks, and metallic highlight punch.",
            recommended_for: "High-stakes rivalries, mechanical/war/finance thrillers, tense confrontation scenes.",
            mood_tags: &["gritty", "thriller", "high_contrast", "steel"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::BleachBypass),
                stock_amount: Some(0.90),
                film_gauge: Some(FilmGauge::Super35),
                contrast: Some(1.12),
                saturation: Some(0.78),
                shadow_tint: Some([-0.02, 0.0, 0.025]),
                halation: Some(0.55),
                grain: Some(0.78),
                vignette: Some(0.38),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "ektachrome",
            name: "Kodak Ektachrome E100 Slide",
            category: "photochemical_film",
            summary: "Transparency reversal S-curve with jewel-like saturated reds/blues, crisp highlight snap, and fine 35mm slide grain.",
            recommended_for: "Travel & design documentaries, product showcases, vivid 1960s-80s magazine photography.",
            mood_tags: &["slide", "vivid", "punchy", "ektachrome"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::Ektachrome100),
                stock_amount: Some(0.88),
                film_gauge: Some(FilmGauge::Super35),
                vibrance: Some(0.18),
                halation: Some(0.35),
                grain: Some(0.42),
                vignette: Some(0.24),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "anamorphic_teal_amber",
            name: "Anamorphic Teal & Amber",
            category: "cinema_blockbuster",
            summary: "AgX display transform + rich cinema teal shadows / amber highlights + gated blue anamorphic lens streak (pair with aspect_matte: scope_239 on 16:9).",
            recommended_for: "Widescreen cinema trailers, tech/AI keynotes, sleek dark-room 3D product reveals.",
            mood_tags: &["anamorphic", "teal_amber", "blockbuster", "flare"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                contrast: Some(1.10),
                shadow_tint: Some([-0.045, 0.015, 0.055]),
                highlight_tint: Some([0.055, 0.022, -0.040]),
                split_balance: Some(0.48),
                halation: Some(0.45),
                anamorphic_flare: Some(0.55),
                anamorphic_tint: Some([0.70, 0.90, 1.30]),
                chromatic_aberration: Some(0.14),
                grain: Some(0.28),
                vignette: Some(0.34),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "two_strip_vintage",
            name: "Two-Strip Technicolor (1930s)",
            category: "photochemical_film",
            summary: "Authentic cyan/vermillion two-color bipack dye curves with antique Super 8/16mm projection texture.",
            recommended_for: "Early 20th-century archival chapters, stylized historical flashbacks.",
            mood_tags: &["vintage", "1930s", "technicolor", "stylized"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                film_stock: Some(FilmStock::TwoStrip),
                stock_amount: Some(0.95),
                film_gauge: Some(FilmGauge::Mm16),
                halation: Some(0.60),
                grain: Some(0.75),
                gate_weave: Some(0.28),
                film_age: Some(0.35),
                vignette: Some(0.40),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "vhs_98",
            name: "VHS Camcorder '98",
            category: "broadcast_tape",
            summary: "Vizvim 525-line NTSC VHS emulation with chroma bandwidth delay, TBC line jitter, tracking noise, and tape bleed.",
            recommended_for: "1990s home-video archival beats, found-footage segments, retro tech history.",
            mood_tags: &["vhs", "90s", "tape", "analog", "archival"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                video_format: Some(VideoFormat::Vhs),
                video_amount: Some(0.88),
                film_age: Some(0.30),
                vignette: Some(0.25),
                grade_vello_overlay: Some(true),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "newsroom_crt",
            name: "1970s Newsroom CRT Tube",
            category: "broadcast_tape",
            summary: "Vizvim 1970s broadcast Tube format with phosphor bloom, soft scanline bandwidth, and subtle warm studio grade.",
            recommended_for: "Historical TV broadcast reconstructions, news desk montages, vintage computing.",
            mood_tags: &["broadcast", "crt", "70s", "newsroom"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                video_format: Some(VideoFormat::Tube70s),
                video_amount: Some(0.85),
                warmth: Some(0.10),
                halation: Some(0.40),
                vignette: Some(0.36),
                grade_vello_overlay: Some(true),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "chiaroscuro_portrait",
            name: "Chiaroscuro Portrait Relight",
            category: "editorial_codex",
            summary: "Vizvim Codex height-field raking key light + Caravaggio umber tenebrism shadows + warm candlelit highlights.",
            recommended_for: "Dramatic archival portrait spotlights, biographical turning points, art history.",
            mood_tags: &["chiaroscuro", "portrait", "dramatic", "editorial"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                editorial_style: Some(EditorialStyle::Chiaroscuro),
                editorial_amount: Some(0.72),
                warmth: Some(0.14),
                grain: Some(0.32),
                vignette: Some(0.42),
                ..Default::default()
            },
        },
        LookPresetMeta {
            id: "banknote_engraving",
            name: "Banknote Engraving Print",
            category: "editorial_codex",
            summary: "Vizvim Banknote line-screen engraving + indigo/vellum print tone with selective vermillion accent preservation.",
            recommended_for: "Economics, finance, patent blueprints, Wall Street / investigative explainers.",
            mood_tags: &["engraving", "finance", "blueprint", "editorial"],
            config: CinemaGradeConfig {
                tone_mapper: Some(ToneMapper::Agx),
                editorial_style: Some(EditorialStyle::BanknoteEngraving),
                editorial_amount: Some(0.88),
                grain: Some(0.28),
                vignette: Some(0.24),
                grade_vello_overlay: Some(true),
                ..Default::default()
            },
        },
    ]
}

fn find_look_preset(id: &str) -> Option<LookPresetMeta> {
    let norm = id.trim().to_ascii_lowercase().replace('-', "_");
    builtin_look_presets()
        .into_iter()
        .find(|p| p.id == norm)
}

/// Resolve a declarative [`CinemaGradeConfig`] (expanding any `look` preset first, then applying explicit overrides).
/// Returns a helpful error with valid preset IDs if an unknown `look` name is provided.
pub fn resolve_grade(cfg: &CinemaGradeConfig) -> Result<ResolvedGrade> {
    let mut base = if let Some(ref look_name) = cfg.look {
        let trimmed = look_name.trim();
        if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("none") {
            CinemaGradeConfig::default()
        } else if let Some(preset) = find_look_preset(trimmed) {
            preset.config
        } else {
            let presets = builtin_look_presets();
            let valid: Vec<&str> = presets.iter().map(|p| p.id).collect();
            let hint = closest_match(trimmed, &valid)
                .map(|s| format!(" Did you mean `{s}`?"))
                .unwrap_or_default();
            bail!(
                "Unknown cinema look preset `{trimmed}`.{hint} Valid looks: [{}]. Run `video-cortex catalog --category looks` for details.",
                valid.join(", ")
            );
        }
    } else {
        CinemaGradeConfig::default()
    };

    // Apply explicit overrides on top of preset base
    macro_rules! ov {
        ($f:ident) => {
            if cfg.$f.is_some() {
                base.$f = cfg.$f.clone();
            }
        };
    }
    ov!(tone_mapper);
    ov!(film_stock);
    ov!(stock_amount);
    ov!(film_gauge);
    ov!(exposure_ev);
    ov!(contrast);
    ov!(saturation);
    ov!(vibrance);
    ov!(warmth);
    ov!(tint);
    ov!(lift);
    ov!(gamma);
    ov!(gain);
    ov!(shadow_tint);
    ov!(highlight_tint);
    ov!(split_balance);
    ov!(halation);
    ov!(halation_spread);
    ov!(diffusion);
    ov!(anamorphic_flare);
    ov!(anamorphic_tint);
    ov!(light_leak);
    ov!(light_leak_origin);
    ov!(grain);
    ov!(grain_mono);
    ov!(gate_weave);
    ov!(lamp_flicker);
    ov!(film_age);
    ov!(vignette);
    ov!(chromatic_aberration);
    ov!(video_format);
    ov!(video_amount);
    ov!(editorial_style);
    ov!(editorial_amount);
    ov!(lut_path);
    ov!(lut_intensity);
    ov!(aspect_matte);
    ov!(grade_vello_overlay);

    let film_stock = base.film_stock.unwrap_or(FilmStock::None);
    let stock_amount = base
        .stock_amount
        .unwrap_or(if film_stock != FilmStock::None { 1.0 } else { 0.0 })
        .clamp(0.0, 1.0);
    let video_format = base.video_format.unwrap_or(VideoFormat::None);
    let video_amount = base
        .video_amount
        .unwrap_or(if video_format != VideoFormat::None { 0.85 } else { 0.0 })
        .clamp(0.0, 1.0);
    let editorial_style = base.editorial_style.unwrap_or(EditorialStyle::None);
    let editorial_amount = base
        .editorial_amount
        .unwrap_or(if editorial_style != EditorialStyle::None { 0.8 } else { 0.0 })
        .clamp(0.0, 1.0);
    let lut_path = base.lut_path.filter(|s| !s.trim().is_empty());
    let lut_intensity = base
        .lut_intensity
        .unwrap_or(if lut_path.is_some() { 1.0 } else { 0.0 })
        .clamp(0.0, 1.0);

    Ok(ResolvedGrade {
        look_id: cfg.look.clone().filter(|s| !s.trim().is_empty() && !s.eq_ignore_ascii_case("none")),
        tone_mapper: base.tone_mapper.unwrap_or(ToneMapper::Aces),
        film_stock,
        stock_amount,
        film_gauge: base.film_gauge.unwrap_or(FilmGauge::Super35),
        exposure_ev: base.exposure_ev.unwrap_or(0.0).clamp(-4.0, 4.0),
        contrast: base.contrast.unwrap_or(1.0).clamp(0.25, 2.5),
        saturation: base.saturation.unwrap_or(1.0).clamp(0.0, 2.5),
        vibrance: base.vibrance.unwrap_or(0.0).clamp(-1.0, 1.0),
        warmth: base.warmth.unwrap_or(0.0).clamp(-1.0, 1.0),
        tint: base.tint.unwrap_or(0.0).clamp(-1.0, 1.0),
        lift: base.lift.unwrap_or([0.0, 0.0, 0.0]),
        gamma: base.gamma.unwrap_or([1.0, 1.0, 1.0]),
        gain: base.gain.unwrap_or([1.0, 1.0, 1.0]),
        shadow_tint: base.shadow_tint.unwrap_or([0.0, 0.0, 0.0]),
        highlight_tint: base.highlight_tint.unwrap_or([0.0, 0.0, 0.0]),
        split_balance: base.split_balance.unwrap_or(0.5).clamp(0.1, 0.9),
        halation: base.halation.unwrap_or(0.0).clamp(0.0, 2.5),
        halation_spread: base.halation_spread.unwrap_or(1.0).clamp(0.25, 4.0),
        diffusion: base.diffusion.unwrap_or(0.0).clamp(0.0, 1.0),
        anamorphic_flare: base.anamorphic_flare.unwrap_or(0.0).clamp(0.0, 1.5),
        anamorphic_tint: base.anamorphic_tint.unwrap_or([0.75, 0.90, 1.25]),
        light_leak: base.light_leak.unwrap_or(0.0).clamp(0.0, 1.5),
        light_leak_origin: base.light_leak_origin.unwrap_or(0).min(4),
        grain: base.grain.unwrap_or(0.0).clamp(0.0, 2.5),
        grain_mono: base.grain_mono.unwrap_or(0.4).clamp(0.0, 1.0),
        gate_weave: base.gate_weave.unwrap_or(0.0).clamp(0.0, 1.5),
        lamp_flicker: base.lamp_flicker.unwrap_or(0.0).clamp(0.0, 1.5),
        film_age: base.film_age.unwrap_or(0.0).clamp(0.0, 1.0),
        vignette: base.vignette.unwrap_or(0.0).clamp(0.0, 1.0),
        chromatic_aberration: base.chromatic_aberration.unwrap_or(0.0).clamp(0.0, 1.0),
        video_format,
        video_amount,
        editorial_style,
        editorial_amount,
        lut_path,
        lut_intensity,
        aspect_matte: base.aspect_matte.unwrap_or(AspectMatte::None),
        grade_vello_overlay: base.grade_vello_overlay.unwrap_or(false),
    })
}

fn closest_match<'a>(needle: &str, candidates: &[&'a str]) -> Option<&'a str> {
    let n = needle.to_ascii_lowercase().replace('-', "_");
    candidates
        .iter()
        .copied()
        .min_by_key(|c| edit_distance(&n, c))
        .filter(|c| edit_distance(&n, c) <= 5)
}

fn edit_distance(a: &str, b: &str) -> usize {
    let a: Vec<char> = a.chars().collect();
    let b: Vec<char> = b.chars().collect();
    let mut prev: Vec<usize> = (0..=b.len()).collect();
    let mut curr = vec![0usize; b.len() + 1];
    for (i, &ca) in a.iter().enumerate() {
        curr[0] = i + 1;
        for (j, &cb) in b.iter().enumerate() {
            let cost = usize::from(ca != cb);
            curr[j + 1] = (prev[j + 1] + 1).min(curr[j] + 1).min(prev[j] + cost);
        }
        std::mem::swap(&mut prev, &mut curr);
    }
    prev[b.len()]
}

// ---------------------------------------------------------------------------
// Adobe `.cube` 3D LUT Parser + Tetrahedral Interpolation Reference
// ---------------------------------------------------------------------------

/// Parsed 3D `.cube` LUT stored in R-fastest (`r + g*N + b*N*N`) `RGBA32F` order ready for GPU `TextureDimension::D3`.
#[derive(Debug, Clone)]
pub struct CubeLut3D {
    pub title: String,
    pub size: u32,
    pub domain_min: [f32; 3],
    pub domain_max: [f32; 3],
    /// Tightly packed `size * size * size` entries as `[r, g, b, 1.0]`.
    pub rgba_f32: Vec<[f32; 4]>,
}

impl CubeLut3D {
    /// Create a tiny 2x2x2 identity 3D LUT (used as default GPU binding when no `.cube` is loaded).
    pub fn identity_2() -> Self {
        let mut rgba_f32 = Vec::with_capacity(8);
        for b in 0..2 {
            for g in 0..2 {
                for r in 0..2 {
                    rgba_f32.push([r as f32, g as f32, b as f32, 1.0]);
                }
            }
        }
        Self {
            title: "Identity".to_string(),
            size: 2,
            domain_min: [0.0, 0.0, 0.0],
            domain_max: [1.0, 1.0, 1.0],
            rgba_f32,
        }
    }

    /// Parse standard Adobe `.cube` 3D LUT text (`LUT_3D_SIZE` 2..=65, `DOMAIN_MIN`, `DOMAIN_MAX`).
    pub fn parse_cube(text: &str) -> Result<Self> {
        let mut title = String::new();
        let mut size: Option<u32> = None;
        let mut domain_min = [0.0_f32; 3];
        let mut domain_max = [1.0_f32; 3];
        let mut entries: Vec<[f32; 4]> = Vec::new();

        for (line_no, raw_line) in text.lines().enumerate() {
            let line = raw_line.split('#').next().unwrap_or("").trim();
            if line.is_empty() {
                continue;
            }
            if let Some(rest) = line.strip_prefix("TITLE") {
                title = rest.trim().trim_matches('"').to_string();
                continue;
            }
            if let Some(rest) = line.strip_prefix("LUT_3D_SIZE") {
                let n: u32 = rest
                    .trim()
                    .parse()
                    .with_context(|| format!("Invalid LUT_3D_SIZE on line {}", line_no + 1))?;
                if !(2..=65).contains(&n) {
                    bail!("LUT_3D_SIZE {n} out of supported range 2..=65");
                }
                size = Some(n);
                entries.reserve((n * n * n) as usize);
                continue;
            }
            if line.starts_with("LUT_1D_SIZE") {
                bail!("1D .cube LUTs are not supported; supply a 3D .cube LUT (LUT_3D_SIZE)");
            }
            if let Some(rest) = line.strip_prefix("DOMAIN_MIN") {
                let vals: Vec<f32> = rest
                    .split_whitespace()
                    .map(|s| s.parse::<f32>())
                    .collect::<std::result::Result<_, _>>()
                    .with_context(|| format!("Invalid DOMAIN_MIN on line {}", line_no + 1))?;
                if vals.len() == 3 {
                    domain_min = [vals[0], vals[1], vals[2]];
                }
                continue;
            }
            if let Some(rest) = line.strip_prefix("DOMAIN_MAX") {
                let vals: Vec<f32> = rest
                    .split_whitespace()
                    .map(|s| s.parse::<f32>())
                    .collect::<std::result::Result<_, _>>()
                    .with_context(|| format!("Invalid DOMAIN_MAX on line {}", line_no + 1))?;
                if vals.len() == 3 {
                    domain_max = [vals[0], vals[1], vals[2]];
                }
                continue;
            }
            let parts: Vec<&str> = line.split_whitespace().collect();
            if parts.len() == 3
                && let (Ok(r), Ok(g), Ok(b)) = (
                    parts[0].parse::<f32>(),
                    parts[1].parse::<f32>(),
                    parts[2].parse::<f32>(),
                )
            {
                entries.push([r, g, b, 1.0]);
            }
        }

        let n = size.context("Missing LUT_3D_SIZE in .cube file")?;
        let expected = (n * n * n) as usize;
        if entries.len() != expected {
            bail!(
                ".cube LUT expected {} RGB entries for size {}^3, found {}",
                expected,
                n,
                entries.len()
            );
        }
        Ok(Self {
            title,
            size: n,
            domain_min,
            domain_max,
            rgba_f32: entries,
        })
    }

    #[inline]
    fn fetch(&self, r: u32, g: u32, b: u32) -> [f32; 3] {
        let n = self.size;
        let idx = (r + g * n + b * n * n) as usize;
        let v = self.rgba_f32[idx];
        [v[0], v[1], v[2]]
    }

    /// Exact 6-tetrahedra tetrahedral interpolation (matches `sample_lut_tetrahedral` in `postfx.wgsl`).
    pub fn sample_tetrahedral(&self, rgb: [f32; 3]) -> [f32; 3] {
        let n_minus_1 = (self.size - 1) as f32;
        let norm = [
            ((rgb[0] - self.domain_min[0]) / (self.domain_max[0] - self.domain_min[0]).max(1e-6))
                .clamp(0.0, 1.0)
                * n_minus_1,
            ((rgb[1] - self.domain_min[1]) / (self.domain_max[1] - self.domain_min[1]).max(1e-6))
                .clamp(0.0, 1.0)
                * n_minus_1,
            ((rgb[2] - self.domain_min[2]) / (self.domain_max[2] - self.domain_min[2]).max(1e-6))
                .clamp(0.0, 1.0)
                * n_minus_1,
        ];
        let max_i = self.size - 1;
        let r0 = (norm[0].floor() as u32).min(max_i);
        let g0 = (norm[1].floor() as u32).min(max_i);
        let b0 = (norm[2].floor() as u32).min(max_i);
        let r1 = (r0 + 1).min(max_i);
        let g1 = (g0 + 1).min(max_i);
        let b1 = (b0 + 1).min(max_i);
        let fr = norm[0] - r0 as f32;
        let fg = norm[1] - g0 as f32;
        let fb = norm[2] - b0 as f32;

        let c000 = self.fetch(r0, g0, b0);
        let c111 = self.fetch(r1, g1, b1);

        let (c1, c2, w0, w1, w2, w3) = if fr >= fg {
            if fg >= fb {
                (self.fetch(r1, g0, b0), self.fetch(r1, g1, b0), 1.0 - fr, fr - fg, fg - fb, fb)
            } else if fr >= fb {
                (self.fetch(r1, g0, b0), self.fetch(r1, g0, b1), 1.0 - fr, fr - fb, fb - fg, fg)
            } else {
                (self.fetch(r0, g0, b1), self.fetch(r1, g0, b1), 1.0 - fb, fb - fr, fr - fg, fg)
            }
        } else if fb > fg {
            (self.fetch(r0, g0, b1), self.fetch(r0, g1, b1), 1.0 - fb, fb - fg, fg - fr, fr)
        } else if fb > fr {
            (self.fetch(r0, g1, b0), self.fetch(r0, g1, b1), 1.0 - fg, fg - fb, fb - fr, fr)
        } else {
            (self.fetch(r0, g1, b0), self.fetch(r1, g1, b0), 1.0 - fg, fg - fr, fr - fb, fb)
        };

        [
            c000[0] * w0 + c1[0] * w1 + c2[0] * w2 + c111[0] * w3,
            c000[1] * w0 + c1[1] * w1 + c2[1] * w2 + c111[1] * w3,
            c000[2] * w0 + c1[2] * w1 + c2[2] * w2 + c111[2] * w3,
        ]
    }
}

/// Validate a [`CinemaGradeConfig`] completely on CPU: verifies preset resolution AND
/// that any referenced `.cube` 3D LUT exists and parses cleanly via `AssetLibrary`.
pub fn validate_grade_and_lut(
    cfg: &CinemaGradeConfig,
    assets: &crate::assets::AssetLibrary,
) -> Result<ResolvedGrade> {
    let resolved = resolve_grade(cfg)?;
    if let Some(ref lp) = resolved.lut_path {
        let bytes = assets
            .load_bytes(lp)
            .with_context(|| format!("Invalid or missing .cube LUT `{lp}`"))?;
        let text = std::str::from_utf8(&bytes)
            .with_context(|| format!("LUT `{lp}` is not valid UTF-8 text"))?;
        let _ = CubeLut3D::parse_cube(text)
            .with_context(|| format!("Failed parsing .cube LUT `{lp}`"))?;
    }
    Ok(resolved)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_16_look_presets_resolve_cleanly() {
        let presets = builtin_look_presets();
        assert_eq!(presets.len(), 16);
        for p in &presets {
            let cfg = CinemaGradeConfig {
                look: Some(p.id.to_string()),
                ..Default::default()
            };
            let resolved = resolve_grade(&cfg).expect("preset must resolve");
            assert_eq!(resolved.look_id.as_deref(), Some(p.id));
        }
    }

    #[test]
    fn unknown_look_suggests_closest_match() {
        let cfg = CinemaGradeConfig {
            look: Some("kodak500t".to_string()),
            ..Default::default()
        };
        let err = resolve_grade(&cfg).unwrap_err().to_string();
        assert!(err.contains("kodak_500t"), "unexpected err: {err}");
        assert!(err.contains("video-cortex catalog"), "unexpected err: {err}");
    }

    #[test]
    fn cube_lut_parse_and_tetrahedral_identity() {
        let cube = r#"
# Test 2x2x2 warm LUT
TITLE "Warm Test"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.0 0.0 0.0
1.0 0.0 0.0
0.0 1.0 0.0
1.0 1.0 0.0
0.0 0.0 1.0
1.0 0.0 1.0
0.0 1.0 1.0
1.0 0.9 0.8
"#;
        let lut = CubeLut3D::parse_cube(cube).expect("parse cube");
        assert_eq!(lut.size, 2);
        let mid = lut.sample_tetrahedral([0.5, 0.5, 0.5]);
        assert!((mid[0] - 0.5).abs() < 1e-4);
        assert!((mid[1] - 0.45).abs() < 1e-4);
        assert!((mid[2] - 0.40).abs() < 1e-4);
    }
}
