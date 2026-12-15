//! Whisper-compatible word-cue timelines, `fframes`-style multi-scene `FilmIr`
//! composition with transition overlaps, and static GPU backdrop fragment caching.

use crate::audio::{AudioMapSpec, AudioTransitionSpec};
use crate::backdrop::draw_backdrops;
use crate::grade::CinemaGradeConfig;
use crate::ir::{AnimValue, AnimatedClipRect, Backdrop, ColorTrack, GradientStop, SceneIr};
use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fmt;
use std::path::Path;
use vello::Scene;

fn default_film_version() -> u32 {
    1
}

/// Single Whisper-aligned spoken word cue inside a scene.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WordCue {
    pub w: String,
    pub t: f64,
    pub f: u32,
}

/// Spoken paragraph time span (in seconds) within a scene's audio track.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct ParagraphSpan {
    pub start: f64,
    pub end: f64,
}

/// Per-scene timing metadata deserialized directly from `timeline.json`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SceneTiming {
    #[serde(default)]
    pub index: u32,
    pub id: String,
    #[serde(default)]
    pub act: String,
    #[serde(default)]
    pub world: String,
    #[serde(default)]
    pub title: String,
    #[serde(alias = "start_sec", default)]
    pub start_sec: f64,
    #[serde(alias = "speech_start_sec", default)]
    pub speech_start_sec: f64,
    #[serde(alias = "speech_end_sec", default)]
    pub speech_end_sec: f64,
    #[serde(alias = "end_sec", default)]
    pub end_sec: f64,
    #[serde(alias = "duration_sec", default)]
    pub duration_sec: f64,
    #[serde(alias = "start_frame", default)]
    pub start_frame: u32,
    #[serde(alias = "speech_start_frame", default)]
    pub speech_start_frame: u32,
    #[serde(alias = "speech_end_frame", default)]
    pub speech_end_frame: u32,
    #[serde(alias = "end_frame", default)]
    pub end_frame: u32,
    #[serde(alias = "duration_in_frames", default)]
    pub duration_in_frames: u32,
    #[serde(alias = "spoken_text", default)]
    pub spoken_text: String,
    #[serde(default)]
    pub paragraphs: Vec<ParagraphSpan>,
    #[serde(default)]
    pub words: Vec<WordCue>,
}

/// Top-level Whisper-aligned audio timeline deserialized directly from `timeline.json`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioTimeline {
    pub fps: u32,
    pub width: u32,
    pub height: u32,
    #[serde(default)]
    pub voice: String,
    #[serde(alias = "total_sec", default)]
    pub total_sec: f64,
    #[serde(alias = "total_frames", default)]
    pub total_frames: u32,
    #[serde(default)]
    pub scenes: Vec<SceneTiming>,
}

impl AudioTimeline {
    /// Load and parse a `timeline.json` file from disk.
    pub fn load(path: &Path) -> Result<Self> {
        let raw = std::fs::read_to_string(path)
            .with_context(|| format!("Failed reading AudioTimeline JSON from {}", path.display()))?;
        let tl: Self = serde_json::from_str(&raw)
            .with_context(|| format!("Failed parsing AudioTimeline JSON from {}", path.display()))?;
        Ok(tl)
    }

    /// Look up a scene timing entry by `id`.
    pub fn scene(&self, id: &str) -> Option<&SceneTiming> {
        self.scenes.iter().find(|s| s.id == id)
    }

    /// Look up a scene timing entry by `id`, returning an error if missing.
    pub fn require_scene(&self, id: &str) -> Result<&SceneTiming> {
        self.scene(id)
            .with_context(|| format!("Missing scene timing `{id}` in AudioTimeline"))
    }
}

impl SceneTiming {
    /// Find the local frame offset inside this scene for the first matching word cue.
    pub fn word_frame(&self, needles: &[&str], fallback_frac: f64) -> u32 {
        word_frame(self, needles, fallback_frac)
    }

    /// Find the first matching word cue at or after `min_frame`.
    pub fn word_frame_after(&self, needles: &[&str], min_frame: u32, fallback_frac: f64) -> u32 {
        word_frame_after(self, needles, min_frame, fallback_frac)
    }

    /// Find the global timestamp (seconds) for the first matching word cue, with fraction fallback.
    pub fn word_sec(&self, needles: &[&str], fallback_frac: f64) -> f64 {
        for wc in &self.words {
            let clean = clean_word_token(&wc.w);
            if matches_needles(&clean, needles) {
                return self.start_sec + wc.t;
            }
        }
        let span = (self.speech_end_sec - self.speech_start_sec).max(0.0);
        if span > 0.0 {
            self.speech_start_sec + fallback_frac * span
        } else {
            self.start_sec + fallback_frac * self.duration_sec.max(0.0)
        }
    }
}

/// Whisper numeral/homophone alias expansion table (`"45"` <-> `"forty-five"`,
/// `"jason"` <-> `"json"`, `"12"` <-> `"twelve"`, `"0d0a"` <-> `"zero-d"`, etc.).
pub const NEEDLE_ALIASES: &[(&str, &[&str])] = &[
    ("thousand", &["000", "120"]),
    ("hundred", &["120", "100"]),
    ("drop", &["vanish", "dropped"]),
    ("three", &["3", "371"]),
    ("seven", &["7", "371"]),
    ("one", &["1", "371"]),
    ("two", &["2"]),
    ("four", &["4"]),
    ("five", &["5"]),
    ("eight", &["8"]),
    ("ten", &["10"]),
    ("twelve", &["12"]),
    ("fourteen", &["14"]),
    ("seventeen", &["17"]),
    ("twenty-two", &["22"]),
    ("twenty-three", &["23"]),
    ("twenty", &["20", "120"]),
    ("forty-five", &["45"]),
    ("forty", &["45", "40"]),
    ("fifty", &["50", "504e470", "89504e470d0a1a0a"]),
    ("sixty-nine", &["69"]),
    ("sixty", &["69", "60"]),
    ("eighty-nine", &["89", "0x89", "89504e470d0a1a0a"]),
    ("ninety-nine", &["99"]),
    ("zero-x-eight-nine", &["0x89", "89"]),
    ("four-e", &["504e470", "89504e470d0a1a0a"]),
    ("four-seven", &["504e470", "89504e470d0a1a0a"]),
    ("zero-d", &["0d0a", "89504e470d0a1a0a"]),
    ("zero-a", &["0a", "0d0a", "89504e470d0a1a0a"]),
    ("one-a", &["1a", "89504e470d0a1a0a"]),
    ("json", &["jason", "jayson"]),
    ("fixed-width", &["fixed"]),
    ("self-describing", &["describing", "self"]),
    ("protobuf", &["protocol"]),
    ("numbered", &["compact", "opposite"]),
    ("summing", &["sum"]),
    ("trusted", &["invariance", "skip"]),
    ("failure", &["fail", "broken"]),
    ("growth", &["grow"]),
    ("grep", &["grape", "paged"]),
    ("point", &["10", "zero"]),
    ("pngs", &["png"]),
    ("trap", &["decoration", "0x89"]),
    ("windows-to-unix", &["windows", "unix"]),
    ("newline", &["line"]),
    ("zero-c", &["0c", "12"]),
    ("one-zero", &["10", "two"]),
    ("one-eight", &["18", "three"]),
];

/// Return all bidirectional alias expansions for `needle` (case-insensitive, deduplicated).
pub fn needle_aliases_for(needle: &str) -> Vec<&'static str> {
    let nd = needle.to_ascii_lowercase();
    if nd.is_empty() {
        return Vec::new();
    }
    let mut out: Vec<&'static str> = Vec::new();
    for &(key, alts) in NEEDLE_ALIASES {
        if key == nd {
            for &alt in alts {
                if !out.contains(&alt) {
                    out.push(alt);
                }
            }
        }
        if alts.contains(&nd.as_str()) && !out.contains(&key) {
            out.push(key);
        }
    }
    out
}

fn clean_word_token(word: &str) -> String {
    word.chars()
        .filter_map(|c| {
            let lc = c.to_ascii_lowercase();
            if lc.is_ascii_alphanumeric() || lc == '-' {
                Some(lc)
            } else {
                None
            }
        })
        .collect()
}

fn matches_needles(clean_word: &str, needles: &[&str]) -> bool {
    for raw_nd in needles {
        let nd = raw_nd.to_ascii_lowercase();
        if nd.is_empty() {
            continue;
        }
        if clean_word.contains(&nd) {
            return true;
        }
        for &(key, alts) in NEEDLE_ALIASES {
            if key == nd && alts.iter().any(|alt| clean_word.contains(alt)) {
                return true;
            }
            if alts.contains(&nd.as_str()) && clean_word.contains(key) {
                return true;
            }
        }
    }
    false
}

/// Find local frame offset inside `scene` for the first matching spoken word cue,
/// expanding bidirectional [`NEEDLE_ALIASES`] with a safe fraction fallback.
pub fn word_frame(scene: &SceneTiming, needles: &[&str], fallback_frac: f64) -> u32 {
    for wc in &scene.words {
        let clean = clean_word_token(&wc.w);
        if matches_needles(&clean, needles) {
            return wc.f;
        }
    }
    ((scene.duration_in_frames as f64) * fallback_frac)
        .round()
        .max(0.0) as u32
}

/// Find the first matching spoken word cue at or after `min_frame` (chains animation beats
/// relatively across variable-length voice narration).
pub fn word_frame_after(
    scene: &SceneTiming,
    needles: &[&str],
    min_frame: u32,
    fallback_frac: f64,
) -> u32 {
    for wc in &scene.words {
        if wc.f < min_frame {
            continue;
        }
        let clean = clean_word_token(&wc.w);
        if matches_needles(&clean, needles) {
            return wc.f;
        }
    }
    let fallback = ((scene.duration_in_frames as f64) * fallback_frac)
        .round()
        .max(0.0) as u32;
    min_frame.max(fallback)
}

// ---------------------------------------------------------------------------
// Multi-Scene FilmIr Composition (`fframes`-style Scenes + Overlap)
// ---------------------------------------------------------------------------

/// Transition style applied across a scene's overlap window with the previous scene.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TransitionKind {
    #[default]
    Cut,
    Crossfade,
    FadeToBlack,
    WipeLeft,
    WhipPanLeft,
    WhipPanRight,
    WhipPanUp,
    WhipPanDown,
    LumaFade,
    LumaFadeBright,
    OpticalCrossZoom,
    DipToWhite,
    SlidePushLeft,
    SlidePushRight,
    FilmBurn,
    AnamorphicStreakWipe,
    ApertureIris,
    FilmSpliceJump,
    TapeDrop,
    GlitchSplit,
    DirectionalWarp,
}

impl TransitionKind {
    pub fn gpu_id(self) -> u32 {
        match self {
            Self::Cut => 0,
            Self::Crossfade => 1,
            Self::FadeToBlack => 2,
            Self::WipeLeft => 3,
            Self::WhipPanLeft => 4,
            Self::WhipPanRight => 5,
            Self::WhipPanUp => 6,
            Self::WhipPanDown => 7,
            Self::LumaFade => 8,
            Self::LumaFadeBright => 9,
            Self::OpticalCrossZoom => 10,
            Self::DipToWhite => 11,
            Self::SlidePushLeft => 12,
            Self::SlidePushRight => 13,
            Self::FilmBurn => 14,
            Self::AnamorphicStreakWipe => 15,
            Self::ApertureIris => 16,
            Self::FilmSpliceJump => 17,
            Self::TapeDrop => 18,
            Self::GlitchSplit => 19,
            Self::DirectionalWarp => 20,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Cut => "cut",
            Self::Crossfade => "crossfade",
            Self::FadeToBlack => "fade_to_black",
            Self::WipeLeft => "wipe_left",
            Self::WhipPanLeft => "whip_pan_left",
            Self::WhipPanRight => "whip_pan_right",
            Self::WhipPanUp => "whip_pan_up",
            Self::WhipPanDown => "whip_pan_down",
            Self::LumaFade => "luma_fade",
            Self::LumaFadeBright => "luma_fade_bright",
            Self::OpticalCrossZoom => "optical_cross_zoom",
            Self::DipToWhite => "dip_to_white",
            Self::SlidePushLeft => "slide_push_left",
            Self::SlidePushRight => "slide_push_right",
            Self::FilmBurn => "film_burn",
            Self::AnamorphicStreakWipe => "anamorphic_streak_wipe",
            Self::ApertureIris => "aperture_iris",
            Self::FilmSpliceJump => "film_splice_jump",
            Self::TapeDrop => "tape_drop",
            Self::GlitchSplit => "glitch_split",
            Self::DirectionalWarp => "directional_warp",
        }
    }

    /// Returns true if this transition requires the dual-frame GPU shader (`transition.wgsl`).
    pub fn requires_gpu_shader(self) -> bool {
        !matches!(
            self,
            Self::Cut | Self::Crossfade | Self::FadeToBlack | Self::WipeLeft
        )
    }

    pub fn all() -> &'static [Self] {
        &[
            Self::Cut,
            Self::Crossfade,
            Self::FadeToBlack,
            Self::WipeLeft,
            Self::WhipPanLeft,
            Self::WhipPanRight,
            Self::WhipPanUp,
            Self::WhipPanDown,
            Self::LumaFade,
            Self::LumaFadeBright,
            Self::OpticalCrossZoom,
            Self::DipToWhite,
            Self::SlidePushLeft,
            Self::SlidePushRight,
            Self::FilmBurn,
            Self::AnamorphicStreakWipe,
            Self::ApertureIris,
            Self::FilmSpliceJump,
            Self::TapeDrop,
            Self::GlitchSplit,
            Self::DirectionalWarp,
        ]
    }
}

/// Single scene entry in a multi-scene [`FilmIr`] timeline.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FilmSceneEntry {
    pub id: String,
    pub scene: SceneIr,
    /// Number of frames this scene overlaps with the end of the preceding scene.
    #[serde(default)]
    pub overlap_prev_frames: u32,
    #[serde(default)]
    pub transition: TransitionKind,
    /// Optional cinema audio transition DSP (J/L-cut, filter sweep, reverse reverb, tape stop, auto-SFX).
    #[serde(default)]
    pub audio_transition: Option<AudioTransitionSpec>,
}

/// Top-level multi-scene film composition IR with optional master audio or declarative mix map.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FilmIr {
    #[serde(default = "default_film_version")]
    pub version: u32,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    #[serde(default)]
    pub audio_path: Option<String>,
    #[serde(default, alias = "audio")]
    pub audio_map: Option<AudioMapSpec>,
    /// Optional global Cinema Grade / Vizvim Film Stock / AgX / `.cube` LUT inherited by all scenes
    /// (individual scenes can override via `scene.grade`).
    #[serde(default)]
    pub grade: Option<CinemaGradeConfig>,
    pub scenes: Vec<FilmSceneEntry>,
}

impl FilmIr {
    /// Load and parse a [`FilmIr`] JSON file from disk.
    pub fn load(path: &Path) -> Result<Self> {
        let raw = std::fs::read_to_string(path)
            .with_context(|| format!("Failed reading FilmIr JSON from {}", path.display()))?;
        let film: Self = serde_json::from_str(&raw)
            .with_context(|| format!("Failed parsing FilmIr JSON from {}", path.display()))?;
        Ok(film)
    }

    /// Precompute exact global frame spans and transition windows for all scenes.
    pub fn compile(&self) -> Result<CompiledFilmTimeline> {
        CompiledFilmTimeline::compile(self)
    }
}

/// Precomputed global frame placement for one scene in a [`CompiledFilmTimeline`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompiledSceneSpan {
    pub scene_index: usize,
    pub id: String,
    pub start_frame: u32,
    pub end_frame: u32,
    pub duration_frames: u32,
    pub overlap_prev_frames: u32,
    pub transition: TransitionKind,
}

/// Active scene slice to render at a specific global frame, including exact blend alpha
/// and optional wipe clip bounds during transition overlap windows.
#[derive(Debug, Clone, PartialEq)]
pub struct ActiveSceneSlice {
    pub scene_index: usize,
    pub scene_id: String,
    pub local_frame: u32,
    /// Compositing blend alpha in `[0.0, 1.0]`.
    pub alpha: f32,
    /// Active transition kind (`TransitionKind::Cut` outside overlap windows).
    pub transition: TransitionKind,
    /// Normalized transition progress in `[0.0, 1.0]` (`0.0` outside overlap windows).
    pub transition_progress: f32,
    /// `true` for the incoming scene during an overlap transition.
    pub is_incoming: bool,
    /// Optional normalized horizontal clip interval `[x_min, x_max]` in `[0.0, 1.0]` (used by `WipeLeft`).
    pub clip_x_norm: Option<[f32; 2]>,
}

/// Precomputed multi-scene timeline with exact `[start_frame, end_frame)` intervals
/// and O(scenes) frame slicing supporting `Overlap` transitions.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CompiledFilmTimeline {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub total_frames: u32,
    pub spans: Vec<CompiledSceneSpan>,
}

impl CompiledFilmTimeline {
    /// Compile a [`FilmIr`] into global frame spans, clamping overlaps safely so at most
    /// two scenes overlap at any global frame.
    pub fn compile(film: &FilmIr) -> Result<Self> {
        if film.width == 0 || film.height == 0 || film.fps == 0 {
            bail!(
                "FilmIr width ({}), height ({}), and fps ({}) must be positive",
                film.width,
                film.height,
                film.fps
            );
        }

        let mut spans: Vec<CompiledSceneSpan> = Vec::with_capacity(film.scenes.len());
        let mut total_frames = 0u32;

        for (idx, entry) in film.scenes.iter().enumerate() {
            let dur = entry.scene.canvas.duration_frames;
            if dur == 0 {
                bail!(
                    "FilmIr scene `{}` (index {idx}) has duration_frames == 0",
                    entry.id
                );
            }

            let (start_frame, effective_overlap) = if let Some(prev) = spans.last() {
                // Keep at most 2 scenes overlapping simultaneously by bounding against the
                // non-overlapping tail of the preceding scene and the incoming scene's duration.
                let prev_available = prev
                    .duration_frames
                    .saturating_sub(prev.overlap_prev_frames);
                let eff = entry.overlap_prev_frames.min(prev_available).min(dur);
                (prev.end_frame.saturating_sub(eff), eff)
            } else {
                (0u32, 0u32)
            };

            let end_frame = start_frame.saturating_add(dur);
            total_frames = total_frames.max(end_frame);

            spans.push(CompiledSceneSpan {
                scene_index: idx,
                id: entry.id.clone(),
                start_frame,
                end_frame,
                duration_frames: dur,
                overlap_prev_frames: effective_overlap,
                transition: entry.transition,
            });
        }

        Ok(Self {
            width: film.width,
            height: film.height,
            fps: film.fps,
            total_frames,
            spans,
        })
    }

    pub fn total_frames(&self) -> u32 {
        self.total_frames
    }

    pub fn total_duration_sec(&self) -> f64 {
        (self.total_frames as f64) / (self.fps.max(1) as f64)
    }

    pub fn spans(&self) -> &[CompiledSceneSpan] {
        &self.spans
    }

    pub fn span_by_id(&self, id: &str) -> Option<&CompiledSceneSpan> {
        self.spans.iter().find(|s| s.id == id)
    }

    /// Return the active scene slice(s) at `global_frame` in bottom-to-top compositing order:
    /// - `0` slices if `global_frame >= total_frames`
    /// - `1` slice during normal playback (`alpha = 1.0`)
    /// - `2` slices `[outgoing, incoming]` during an overlap window with exact transition weights.
    pub fn active_scenes_at(&self, global_frame: u32) -> Vec<ActiveSceneSlice> {
        if global_frame >= self.total_frames {
            return Vec::new();
        }

        let active: Vec<&CompiledSceneSpan> = self
            .spans
            .iter()
            .filter(|s| global_frame >= s.start_frame && global_frame < s.end_frame)
            .collect();

        match active.as_slice() {
            [] => Vec::new(),
            [only] => vec![ActiveSceneSlice {
                scene_index: only.scene_index,
                scene_id: only.id.clone(),
                local_frame: global_frame - only.start_frame,
                alpha: 1.0,
                transition: TransitionKind::Cut,
                transition_progress: 0.0,
                is_incoming: false,
                clip_x_norm: None,
            }],
            [outgoing, incoming, ..] => {
                let overlap_len = outgoing
                    .end_frame
                    .saturating_sub(incoming.start_frame)
                    .max(1);
                let offset = global_frame.saturating_sub(incoming.start_frame);
                // Midpoint-sampled progress in (0.0, 1.0), symmetric across the overlap window.
                let p = (((offset as f32) + 0.5) / (overlap_len as f32)).clamp(0.0, 1.0);
                let kind = incoming.transition;

                let (out_alpha, in_alpha, out_clip, in_clip) = match kind {
                    TransitionKind::Cut => {
                        if p < 0.5 {
                            (1.0, 0.0, None, None)
                        } else {
                            (0.0, 1.0, None, None)
                        }
                    }
                    TransitionKind::Crossfade => (1.0 - p, p, None, None),
                    TransitionKind::FadeToBlack => {
                        if p < 0.5 {
                            ((1.0 - 2.0 * p).clamp(0.0, 1.0), 0.0, None, None)
                        } else {
                            (0.0, ((p - 0.5) * 2.0).clamp(0.0, 1.0), None, None)
                        }
                    }
                    TransitionKind::WipeLeft => {
                        let split = (1.0 - p).clamp(0.0, 1.0);
                        (1.0, 1.0, Some([0.0, split]), Some([split, 1.0]))
                    }
                    // All GPU-shader cinema transitions render both outgoing & incoming at full alpha
                    // and delegate blending/warping/burns to `transition.wgsl`.
                    _ => (1.0, 1.0, None, None),
                };

                vec![
                    ActiveSceneSlice {
                        scene_index: outgoing.scene_index,
                        scene_id: outgoing.id.clone(),
                        local_frame: global_frame - outgoing.start_frame,
                        alpha: out_alpha,
                        transition: kind,
                        transition_progress: p,
                        is_incoming: false,
                        clip_x_norm: out_clip,
                    },
                    ActiveSceneSlice {
                        scene_index: incoming.scene_index,
                        scene_id: incoming.id.clone(),
                        local_frame: global_frame - incoming.start_frame,
                        alpha: in_alpha,
                        transition: kind,
                        transition_progress: p,
                        is_incoming: true,
                        clip_x_norm: in_clip,
                    },
                ]
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Static Subtree GPU Fragment Cache (`StaticBackdropCache`)
// ---------------------------------------------------------------------------

fn is_anim_static(val: &AnimValue) -> bool {
    matches!(val, AnimValue::Constant(_))
}

fn is_color_static(track: &ColorTrack) -> bool {
    matches!(track, ColorTrack::Static(_))
}

fn is_opt_color_static(track: Option<&ColorTrack>) -> bool {
    track.is_none_or(is_color_static)
}

fn is_clip_rect_static(clip_rect: Option<&AnimatedClipRect>) -> bool {
    clip_rect.is_none_or(|cr| {
        is_anim_static(&cr.x)
            && is_anim_static(&cr.y)
            && is_anim_static(&cr.width)
            && is_anim_static(&cr.height)
    })
}

fn are_stops_static(stops: &[GradientStop]) -> bool {
    stops.iter().all(|s| is_color_static(&s.color))
}

/// Return `true` iff a single [`Backdrop`] has no animated colors, opacities, clips, or split tracks.
pub fn backdrop_is_static(backdrop: &Backdrop) -> bool {
    match backdrop {
        Backdrop::Solid {
            color,
            opacity,
            clip_rect,
        } => {
            is_color_static(color)
                && is_anim_static(opacity)
                && is_clip_rect_static(clip_rect.as_ref())
        }
        Backdrop::LinearGradient {
            stops,
            opacity,
            clip_rect,
            ..
        }
        | Backdrop::RadialGradient {
            stops,
            opacity,
            clip_rect,
            ..
        } => {
            are_stops_static(stops)
                && is_anim_static(opacity)
                && is_clip_rect_static(clip_rect.as_ref())
        }
        Backdrop::DotGrid {
            color,
            opacity,
            clip_rect,
            ..
        } => {
            is_color_static(color)
                && is_anim_static(opacity)
                && is_clip_rect_static(clip_rect.as_ref())
        }
        Backdrop::BlueprintGrid {
            minor_color,
            major_color,
            opacity,
            clip_rect,
            ..
        } => {
            is_color_static(minor_color)
                && is_color_static(major_color)
                && is_anim_static(opacity)
                && is_clip_rect_static(clip_rect.as_ref())
        }
        Backdrop::MathGrid {
            grid_color,
            sub_grid_color,
            axis_color,
            opacity,
            clip_rect,
            ..
        } => {
            is_color_static(grid_color)
                && is_opt_color_static(sub_grid_color.as_ref())
                && is_opt_color_static(axis_color.as_ref())
                && is_anim_static(opacity)
                && is_clip_rect_static(clip_rect.as_ref())
        }
        Backdrop::SplitStage {
            split_x,
            left_color,
            right_color,
            divider_color,
            ..
        } => {
            is_anim_static(split_x)
                && is_color_static(left_color)
                && is_color_static(right_color)
                && is_opt_color_static(divider_color.as_ref())
        }
    }
}

/// Return `true` iff every backdrop in `ir` is frame-invariant and safe to cache as a Vello fragment.
pub fn backdrops_are_static(ir: &SceneIr) -> bool {
    ir.backdrops.iter().all(backdrop_is_static)
}

struct CachedBackdropEntry {
    width: u32,
    height: u32,
    backdrop_count: usize,
    fragment: Scene,
}

/// Caches pre-encoded `vello::Scene` fragments for static procedural backdrops (dot grids,
/// blueprint grids, math grids, gradients) keyed by `scene_key`, avoiding per-frame re-tessellation.
#[derive(Default)]
pub struct StaticBackdropCache {
    entries: HashMap<String, CachedBackdropEntry>,
    hits: u64,
    misses: u64,
}

impl fmt::Debug for StaticBackdropCache {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("StaticBackdropCache")
            .field("cached_scenes", &self.entries.len())
            .field("hits", &self.hits)
            .field("misses", &self.misses)
            .finish()
    }
}

impl StaticBackdropCache {
    pub fn new() -> Self {
        Self::default()
    }

    /// If `ir`'s backdrops are static, build the backdrop `vello::Scene` fragment once (cached
    /// under `key`), append it to `target` via `target.append(cached, None)`, and return `Ok(true)`.
    ///
    /// If any backdrop in `ir` is animated, returns `Ok(false)` without modifying `target` so the
    /// caller can fall back to dynamic per-frame [`draw_backdrops`].
    pub fn append_cached_backdrops(
        &mut self,
        key: &str,
        ir: &SceneIr,
        target: &mut Scene,
    ) -> Result<bool> {
        if ir.canvas.width == 0 || ir.canvas.height == 0 {
            bail!(
                "SceneIr canvas dimensions must be positive (got {}x{})",
                ir.canvas.width,
                ir.canvas.height
            );
        }
        if !backdrops_are_static(ir) {
            return Ok(false);
        }
        if ir.backdrops.is_empty() {
            return Ok(true);
        }

        let cache_valid = self.entries.get(key).is_some_and(|entry| {
            entry.width == ir.canvas.width
                && entry.height == ir.canvas.height
                && entry.backdrop_count == ir.backdrops.len()
        });

        if cache_valid {
            self.hits += 1;
            if let Some(entry) = self.entries.get(key) {
                target.append(&entry.fragment, None);
            }
            return Ok(true);
        }

        self.misses += 1;
        let mut fragment = Scene::new();
        draw_backdrops(
            &mut fragment,
            &ir.backdrops,
            ir.canvas.width as f64,
            ir.canvas.height as f64,
            0.0,
            ir.canvas.fps.max(1) as f64,
        );
        target.append(&fragment, None);
        self.entries.insert(
            key.to_string(),
            CachedBackdropEntry {
                width: ir.canvas.width,
                height: ir.canvas.height,
                backdrop_count: ir.backdrops.len(),
                fragment,
            },
        );
        Ok(true)
    }

    /// Remove a cached scene fragment by `key`. Returns `true` if an entry was removed.
    pub fn invalidate(&mut self, key: &str) -> bool {
        self.entries.remove(key).is_some()
    }

    /// Clear all cached backdrop fragments and reset hit/miss counters.
    pub fn clear(&mut self) {
        self.entries.clear();
        self.hits = 0;
        self.misses = 0;
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn hits(&self) -> u64 {
        self.hits
    }

    pub fn misses(&self) -> u64 {
        self.misses
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ir::{CanvasConfig, ColorKeyframe, Easing, InterpolateConfig, SpringConfig};

    fn sample_scene_ir(duration_frames: u32, backdrops: Vec<Backdrop>) -> SceneIr {
        SceneIr {
            version: 1,
            canvas: CanvasConfig {
                width: 1920,
                height: 1080,
                fps: 30,
                duration_frames,
                bg_color: ColorTrack::Static("#0B101B".to_string()),
            },
            fonts: HashMap::new(),
            meta: None,
            cinema: None,
            shader: None,
            grade: None,
            backdrops,
            nodes: Vec::new(),
        }
    }

    #[test]
    fn parse_whisper_timeline_json_and_bidirectional_word_cues() {
        let json = r#"{
            "fps": 30,
            "width": 1920,
            "height": 1080,
            "voice": "Fish Audio S2 Pro",
            "totalSec": 36.787,
            "totalFrames": 1104,
            "scenes": [
                {
                    "index": 0,
                    "id": "s01_cold_open",
                    "act": "Cold Open",
                    "world": "vox_paper_terminal",
                    "title": "The Silent 1,000x Bug",
                    "startSec": 0.0,
                    "speechStartSec": 0.9,
                    "speechEndSec": 35.387,
                    "endSec": 36.787,
                    "durationSec": 36.787,
                    "startFrame": 0,
                    "speechStartFrame": 27,
                    "speechEndFrame": 1062,
                    "endFrame": 1104,
                    "durationInFrames": 1104,
                    "spokenText": "Automated order for 120,000 parts in Jason.",
                    "paragraphs": [
                        { "stem": "01_p1", "start": 0.9, "end": 9.417, "expectedWords": 26 }
                    ],
                    "words": [
                        { "w": "120", "t": 3.22, "f": 97 },
                        { "w": ",000", "t": 3.84, "f": 115 },
                        { "w": "Jason,", "t": 5.00, "f": 150 },
                        { "w": "45", "t": 6.00, "f": 180 },
                        { "w": "twelve", "t": 7.00, "f": 210 },
                        { "w": "0d0a", "t": 8.00, "f": 240 },
                        { "w": "forty-five", "t": 9.00, "f": 270 },
                        { "w": "JSON", "t": 10.00, "f": 300 },
                        { "w": "12", "t": 11.00, "f": 330 },
                        { "w": "zero-d", "t": 12.00, "f": 360 }
                    ]
                }
            ]
        }"#;

        let tl: AudioTimeline = serde_json::from_str(json).expect("parse AudioTimeline JSON");
        assert_eq!(tl.fps, 30);
        assert_eq!(tl.total_frames, 1104);
        let sc = tl.require_scene("s01_cold_open").expect("find scene");
        assert_eq!(sc.paragraphs.len(), 1);
        assert!((sc.paragraphs[0].start - 0.9).abs() < 1e-6);

        // Forward alias expansion (English word -> Whisper numeral/homophone)
        assert_eq!(word_frame(sc, &["thousand"], 0.5), 97); // matches "120"
        assert_eq!(word_frame(sc, &["json"], 0.5), 150); // matches "Jason,"
        assert_eq!(word_frame(sc, &["forty-five"], 0.5), 180); // matches "45"
        assert_eq!(word_frame(sc, &["zero-d"], 0.5), 240); // matches "0d0a"

        // Reverse alias expansion (numeral/homophone -> English spoken form)
        assert_eq!(word_frame_after(sc, &["12"], 150, 0.5), 210); // matches "twelve" (skipping "120" at 97)
        assert_eq!(word_frame_after(sc, &["45"], 200, 0.5), 270); // matches "forty-five"
        assert_eq!(word_frame_after(sc, &["jason"], 200, 0.5), 300); // matches "JSON"
        assert_eq!(word_frame_after(sc, &["twelve"], 250, 0.5), 330); // matches "12"
        assert_eq!(word_frame_after(sc, &["0d0a"], 300, 0.5), 360); // matches "zero-d"

        // Fallback when no word matches
        assert_eq!(word_frame(sc, &["nonexistent_token"], 0.5), 552);
        assert_eq!(word_frame_after(sc, &["nonexistent_token"], 700, 0.5), 700);
        assert_eq!(word_frame_after(sc, &["nonexistent_token"], 400, 0.5), 552);

        // Bidirectional alias helper
        assert!(needle_aliases_for("45").contains(&"forty-five"));
        assert!(needle_aliases_for("forty-five").contains(&"45"));
        assert!(needle_aliases_for("jason").contains(&"json"));
        assert!(needle_aliases_for("json").contains(&"jason"));
        assert!(needle_aliases_for("0d0a").contains(&"zero-d"));
        assert!(needle_aliases_for("zero-d").contains(&"0d0a"));
    }

    #[test]
    fn compiled_film_timeline_overlaps_and_transitions() {
        let film = FilmIr {
            version: 1,
            width: 1920,
            height: 1080,
            fps: 30,
            audio_path: Some("final_mix.wav".to_string()),
            audio_map: Some(AudioMapSpec::default()),
            grade: None,
            scenes: vec![
                FilmSceneEntry {
                    id: "s01".to_string(),
                    scene: sample_scene_ir(40, vec![]),
                    overlap_prev_frames: 0,
                    transition: TransitionKind::Cut,
                    audio_transition: None,
                },
                FilmSceneEntry {
                    id: "s02".to_string(),
                    scene: sample_scene_ir(40, vec![]),
                    overlap_prev_frames: 10,
                    transition: TransitionKind::Crossfade,
                    audio_transition: None,
                },
                FilmSceneEntry {
                    id: "s03".to_string(),
                    scene: sample_scene_ir(40, vec![]),
                    overlap_prev_frames: 10,
                    transition: TransitionKind::FadeToBlack,
                    audio_transition: None,
                },
                FilmSceneEntry {
                    id: "s04".to_string(),
                    scene: sample_scene_ir(40, vec![]),
                    overlap_prev_frames: 10,
                    transition: TransitionKind::WipeLeft,
                    audio_transition: None,
                },
            ],
        };

        // Serde roundtrip check on FilmIr + TransitionKind snake_case
        let serialized = serde_json::to_string(&film).expect("serialize FilmIr");
        assert!(serialized.contains("\"crossfade\""));
        assert!(serialized.contains("\"fade_to_black\""));
        assert!(serialized.contains("\"wipe_left\""));
        let reparsed: FilmIr = serde_json::from_str(&serialized).expect("deserialize FilmIr");
        assert_eq!(reparsed.scenes.len(), 4);

        let compiled = film.compile().expect("compile FilmIr");
        // Spans: [0,40), [30,70), [60,100), [90,130) => total = 130
        assert_eq!(compiled.total_frames(), 130);
        assert_eq!(compiled.spans()[0].start_frame, 0);
        assert_eq!(compiled.spans()[0].end_frame, 40);
        assert_eq!(compiled.spans()[1].start_frame, 30);
        assert_eq!(compiled.spans()[1].end_frame, 70);
        assert_eq!(compiled.spans()[2].start_frame, 60);
        assert_eq!(compiled.spans()[2].end_frame, 100);
        assert_eq!(compiled.spans()[3].start_frame, 90);
        assert_eq!(compiled.spans()[3].end_frame, 130);

        // Normal single-scene frame
        let single = compiled.active_scenes_at(15);
        assert_eq!(single.len(), 1);
        assert_eq!(single[0].scene_id, "s01");
        assert_eq!(single[0].local_frame, 15);
        assert!((single[0].alpha - 1.0).abs() < 1e-6);

        // Crossfade overlap window [30, 40): outgoing alpha drops, incoming alpha rises, sum == 1.0
        let mut prev_in_alpha = 0.0_f32;
        for f in 30..40 {
            let slices = compiled.active_scenes_at(f);
            assert_eq!(slices.len(), 2);
            assert_eq!(slices[0].scene_id, "s01");
            assert_eq!(slices[1].scene_id, "s02");
            assert_eq!(slices[0].local_frame, f);
            assert_eq!(slices[1].local_frame, f - 30);
            assert!(!slices[0].is_incoming && slices[1].is_incoming);
            assert!((slices[0].alpha + slices[1].alpha - 1.0).abs() < 1e-5);
            assert!(slices[1].alpha > prev_in_alpha);
            prev_in_alpha = slices[1].alpha;
        }

        // FadeToBlack overlap window [60, 70): first half fades out s02, second half fades in s03
        let ftb_early = compiled.active_scenes_at(61);
        assert_eq!(ftb_early.len(), 2);
        assert!(ftb_early[0].alpha > 0.0 && ftb_early[1].alpha == 0.0);
        let ftb_late = compiled.active_scenes_at(68);
        assert_eq!(ftb_late.len(), 2);
        assert!(ftb_late[0].alpha == 0.0 && ftb_late[1].alpha > 0.0);

        // WipeLeft overlap window [90, 100): complementary normalized clip ranges
        let wipe = compiled.active_scenes_at(95);
        assert_eq!(wipe.len(), 2);
        assert_eq!(wipe[0].alpha, 1.0);
        assert_eq!(wipe[1].alpha, 1.0);
        let c_out = wipe[0].clip_x_norm.expect("outgoing wipe clip");
        let c_in = wipe[1].clip_x_norm.expect("incoming wipe clip");
        assert!((c_out[0] - 0.0).abs() < 1e-6);
        assert!((c_out[1] - c_in[0]).abs() < 1e-6);
        assert!((c_in[1] - 1.0).abs() < 1e-6);

        // Out-of-range frame
        assert!(compiled.active_scenes_at(130).is_empty());
    }

    #[test]
    fn static_backdrop_cache_hits_and_dynamic_bypass() {
        let static_ir = sample_scene_ir(
            60,
            vec![
                Backdrop::Solid {
                    color: ColorTrack::Static("#0B101B".to_string()),
                    opacity: AnimValue::Constant(1.0),
                    clip_rect: None,
                },
                Backdrop::DotGrid {
                    spacing: 40.0,
                    radius: 1.5,
                    color: ColorTrack::Static("#FFFFFF22".to_string()),
                    opacity: AnimValue::Constant(1.0),
                    clip_rect: None,
                },
                Backdrop::BlueprintGrid {
                    minor_spacing: 32.0,
                    major_every: 4,
                    minor_color: ColorTrack::Static("#38BDF820".to_string()),
                    major_color: ColorTrack::Static("#38BDF844".to_string()),
                    opacity: AnimValue::Constant(0.8),
                    clip_rect: None,
                },
            ],
        );

        assert!(backdrops_are_static(&static_ir));

        let mut cache = StaticBackdropCache::new();
        let mut target_a = Scene::new();
        let used_a = cache
            .append_cached_backdrops("s01_static", &static_ir, &mut target_a)
            .expect("cache miss build");
        assert!(used_a);
        assert_eq!(cache.misses(), 1);
        assert_eq!(cache.hits(), 0);
        assert_eq!(cache.len(), 1);
        assert!(!target_a.encoding().is_empty());

        let mut target_b = Scene::new();
        let used_b = cache
            .append_cached_backdrops("s01_static", &static_ir, &mut target_b)
            .expect("cache hit append");
        assert!(used_b);
        assert_eq!(cache.misses(), 1);
        assert_eq!(cache.hits(), 1);
        assert!(!target_b.encoding().is_empty());

        // Dynamic color keyframes must bypass cache
        let dynamic_color_ir = sample_scene_ir(
            60,
            vec![Backdrop::Solid {
                color: ColorTrack::Keyframes {
                    keyframes: vec![
                        ColorKeyframe {
                            frame: 0.0,
                            color: "#000000".to_string(),
                            easing: Easing::Linear,
                        },
                        ColorKeyframe {
                            frame: 30.0,
                            color: "#FFFFFF".to_string(),
                            easing: Easing::Linear,
                        },
                    ],
                },
                opacity: AnimValue::Constant(1.0),
                clip_rect: None,
            }],
        );
        assert!(!backdrops_are_static(&dynamic_color_ir));
        let mut target_dyn = Scene::new();
        assert!(
            !cache
                .append_cached_backdrops("s02_dyn_color", &dynamic_color_ir, &mut target_dyn)
                .expect("dynamic color check")
        );
        assert!(target_dyn.encoding().is_empty());

        // Dynamic clip_rect must bypass cache
        let dynamic_clip_ir = sample_scene_ir(
            60,
            vec![Backdrop::DotGrid {
                spacing: 32.0,
                radius: 1.0,
                color: ColorTrack::Static("#FFFFFF33".to_string()),
                opacity: AnimValue::Constant(1.0),
                clip_rect: Some(AnimatedClipRect {
                    x: AnimValue::Constant(0.0),
                    y: AnimValue::Constant(0.0),
                    width: AnimValue::Interpolate(InterpolateConfig {
                        input: vec![0.0, 30.0],
                        output: vec![0.0, 1.0],
                        easing: Easing::EaseOutCubic,
                        clamp: true,
                    }),
                    height: AnimValue::Constant(1.0),
                    normalized: true,
                }),
            }],
        );
        assert!(!backdrops_are_static(&dynamic_clip_ir));
        assert!(
            !cache
                .append_cached_backdrops("s03_dyn_clip", &dynamic_clip_ir, &mut target_dyn)
                .expect("dynamic clip check")
        );

        // Dynamic SplitStage spring must bypass cache
        let dynamic_split_ir = sample_scene_ir(
            60,
            vec![Backdrop::SplitStage {
                split_x: AnimValue::Spring {
                    spring: SpringConfig {
                        from: 0.0,
                        to: 0.5,
                        start_frame: 0.0,
                        stiffness: 170.0,
                        damping: 20.0,
                        mass: 1.0,
                        initial_velocity: 0.0,
                    },
                },
                left_color: ColorTrack::Static("#111111".to_string()),
                right_color: ColorTrack::Static("#222222".to_string()),
                divider_color: None,
                divider_width: 2.0,
            }],
        );
        assert!(!backdrops_are_static(&dynamic_split_ir));

        assert!(cache.invalidate("s01_static"));
        assert!(cache.is_empty());
    }
}
