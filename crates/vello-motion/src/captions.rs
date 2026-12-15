//! Automatic word-synced documentary caption generation from `timeline.json`
//! (produced by `voice_cast.py` or Whisper forced alignment).
//!
//! Groups each scene's spoken `words[]` into crisp 3–6 word chunks and injects
//! `visible_range`-gated `RichText` overlay nodes with per-word cue-frame highlighting
//! cleanly into matching scenes of a [`FilmIr`].

use crate::anim::parse_color_rgba;
use crate::ir::{
    AlignKind, AnimValue, ColorKeyframe, ColorTrack, Dim, DropShadow, Easing, Edges, FlexDir,
    FontWeight, JustifyKind, Keyframe, LayoutStyle, Node, NodeKind, PositionKind, TextAlign,
    TransformSpec,
};
use crate::timeline::FilmIr;
use crate::viz::{RichSpan, RichTextSpec};
use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

/// Prefix applied to all auto-generated caption nodes so re-running caption injection
/// replaces prior captions idempotently without duplicating overlays.
pub const CAPTION_NODE_ID_PREFIX: &str = "vc_caption_";

/// Visual typography preset for word-synced documentary captions.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CaptionStyle {
    /// Bold centered editorial captions with a Vox-style active-word marker highlight pill.
    #[default]
    EditorialKaraoke,
    /// Clean documentary subtitle bar with active-word color shift and crisp underline.
    MinimalSubtitle,
    /// Left-anchored cinema lower-third card with accent rule, optional speaker tag, and active-word color.
    CinemaLowerThird,
}

impl CaptionStyle {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::EditorialKaraoke => "editorial_karaoke",
            Self::MinimalSubtitle => "minimal_subtitle",
            Self::CinemaLowerThird => "cinema_lower_third",
        }
    }

    /// Parse CLI / JSON style identifiers loosely (snake_case, kebab-case, or short aliases).
    pub fn from_str_loose(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().replace('-', "_").as_str() {
            "editorial_karaoke" | "karaoke" | "editorial" => Some(Self::EditorialKaraoke),
            "minimal_subtitle" | "minimal" | "subtitle" | "subtitles" => Some(Self::MinimalSubtitle),
            "cinema_lower_third" | "lower_third" | "cinema" => Some(Self::CinemaLowerThird),
            _ => None,
        }
    }
}

fn default_max_words_per_chunk() -> usize {
    5
}

fn default_caption_font_size() -> f64 {
    44.0
}

fn default_bottom_margin_px() -> f64 {
    120.0
}

fn default_caption_highlight_color() -> String {
    "#FFE24A".to_string()
}

fn default_caption_base_color() -> String {
    "#F8FAFC".to_string()
}

fn default_true() -> bool {
    true
}

/// Configuration for automatic word-synced documentary caption generation.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CaptionConfig {
    #[serde(default)]
    pub style: CaptionStyle,
    #[serde(default = "default_max_words_per_chunk")]
    pub max_words_per_chunk: usize,
    #[serde(default = "default_caption_font_size")]
    pub font_size: f64,
    #[serde(default = "default_bottom_margin_px")]
    pub bottom_margin_px: f64,
    #[serde(default = "default_caption_highlight_color")]
    pub highlight_color: String,
    #[serde(default = "default_caption_base_color")]
    pub base_color: String,
    #[serde(default = "default_true")]
    pub bg_pill: bool,
}

impl Default for CaptionConfig {
    fn default() -> Self {
        Self {
            style: CaptionStyle::EditorialKaraoke,
            max_words_per_chunk: default_max_words_per_chunk(),
            font_size: default_caption_font_size(),
            bottom_margin_px: default_bottom_margin_px(),
            highlight_color: default_caption_highlight_color(),
            base_color: default_caption_base_color(),
            bg_pill: true,
        }
    }
}

/// Tolerant deserializer for `timeline.json` supporting both `voice_cast.py` / `AudioTimeline`
/// (`camelCase`) and Whisper alignment (`snake_case`) payloads.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawTimeline {
    #[serde(default)]
    fps: Option<u32>,
    #[serde(default)]
    scenes: Vec<RawSceneTiming>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct RawSceneTiming {
    #[serde(default)]
    index: Option<usize>,
    #[serde(default)]
    id: String,
    #[serde(default)]
    speaker: Option<String>,
    #[serde(alias = "start_frame", default)]
    start_frame: u32,
    #[serde(default)]
    words: Vec<RawWordCue>,
}

#[derive(Debug, Deserialize)]
struct RawWordCue {
    #[serde(alias = "word", alias = "text", default)]
    w: String,
    #[serde(alias = "start", alias = "time", default)]
    t: Option<f64>,
    #[serde(alias = "frame", default)]
    f: Option<u32>,
    #[serde(alias = "end", default)]
    end_t: Option<f64>,
}

#[derive(Debug, Clone)]
struct NormWord {
    text: String,
    start_sec: f64,
    start_frame: u32,
    end_frame_hint: Option<u32>,
}

fn normalize_scene_words(
    raw_words: &[RawWordCue],
    timeline_fps: u32,
    scene_fps: u32,
    scene_start_frame: u32,
    scene_dur_frames: u32,
) -> Vec<NormWord> {
    if raw_words.is_empty() || scene_dur_frames == 0 {
        return Vec::new();
    }
    let tl_fps = timeline_fps.max(1) as f64;
    let sc_fps = scene_fps.max(1) as f64;

    let mut out: Vec<NormWord> = Vec::with_capacity(raw_words.len());
    for rw in raw_words {
        let text = rw.w.trim();
        if text.is_empty() {
            continue;
        }
        let start_sec = rw
            .t
            .filter(|v| v.is_finite() && *v >= 0.0)
            .unwrap_or_else(|| (rw.f.unwrap_or(0) as f64) / tl_fps);

        let raw_f = if timeline_fps == scene_fps {
            rw.f.unwrap_or_else(|| (start_sec * sc_fps).round().max(0.0) as u32)
        } else {
            (start_sec * sc_fps).round().max(0.0) as u32
        };

        let end_hint = rw
            .end_t
            .filter(|v| v.is_finite() && *v > start_sec)
            .map(|e| (e * sc_fps).round().max(0.0) as u32);

        out.push(NormWord {
            text: text.to_string(),
            start_sec,
            start_frame: raw_f,
            end_frame_hint: end_hint,
        });
    }

    if out.is_empty() {
        return out;
    }

    // Auto-shift if a Whisper exporter emitted global frames instead of scene-local frames.
    if scene_start_frame > 0 {
        let min_f = out.iter().map(|w| w.start_frame).min().unwrap_or(0);
        let max_f = out.iter().map(|w| w.start_frame).max().unwrap_or(0);
        if min_f >= scene_start_frame && max_f >= scene_dur_frames {
            for w in &mut out {
                w.start_frame = w.start_frame.saturating_sub(scene_start_frame);
                if let Some(eh) = w.end_frame_hint {
                    w.end_frame_hint = Some(eh.saturating_sub(scene_start_frame));
                }
            }
        }
    }

    // Clamp to valid scene frame bounds and enforce monotonic ordering.
    let max_start = scene_dur_frames.saturating_sub(1);
    let mut prev = 0u32;
    for (i, w) in out.iter_mut().enumerate() {
        let clamped = w.start_frame.min(max_start);
        w.start_frame = if i == 0 { clamped } else { clamped.max(prev) };
        prev = w.start_frame;
        if let Some(eh) = w.end_frame_hint {
            w.end_frame_hint = Some(eh.min(scene_dur_frames).max(w.start_frame.saturating_add(1)));
        }
    }

    out
}

fn ends_strong_punct(word: &str) -> bool {
    let trimmed = word.trim_end_matches(|c: char| matches!(c, '"' | '\'' | ')' | ']' | '”' | '’'));
    trimmed.ends_with(['.', '!', '?', ';', ':', '—'])
}

fn ends_soft_punct(word: &str) -> bool {
    let trimmed = word.trim_end_matches(|c: char| matches!(c, '"' | '\'' | ')' | ']' | '”' | '’'));
    trimmed.ends_with(',')
}

/// Group scene words into crisp documentary chunks (respecting `max_words_per_chunk`,
/// natural punctuation breaks, speech pauses, and avoiding 1-word trailing orphans).
fn group_words_into_chunks(words: &[NormWord], max_words: usize) -> Vec<Vec<NormWord>> {
    let cap = max_words.clamp(1, 12);
    if words.is_empty() {
        return Vec::new();
    }

    let mut chunks: Vec<Vec<NormWord>> = Vec::new();
    let mut cur: Vec<NormWord> = Vec::with_capacity(cap);

    for (i, w) in words.iter().enumerate() {
        // Long vocal pause starts a fresh chunk cleanly once current chunk has >= 2 words
        if cur.len() >= 2
            && let Some(prev) = cur.last()
            && (w.start_sec - prev.start_sec) >= 0.65
        {
            chunks.push(std::mem::take(&mut cur));
        }

        cur.push(w.clone());

        let next_gap = words
            .get(i + 1)
            .map(|n| (n.start_sec - w.start_sec).max(0.0))
            .unwrap_or(0.0);

        let hit_cap = cur.len() >= cap;
        let strong_break = ends_strong_punct(&w.text) && (cur.len() >= 2 || next_gap >= 0.35);
        let soft_break = ends_soft_punct(&w.text) && cur.len() >= 3.min(cap);

        if hit_cap || strong_break || soft_break {
            chunks.push(std::mem::take(&mut cur));
        }
    }

    if !cur.is_empty() {
        chunks.push(cur);
    }

    // Orphan rebalance: if a trailing 1-word chunk follows a >=4-word non-terminal chunk,
    // pull one word forward so phrasing reads cleanly (e.g. 3+2 instead of 4+1).
    if cap >= 4 && chunks.len() >= 2 {
        for idx in 1..chunks.len() {
            if chunks[idx].len() == 1 && chunks[idx - 1].len() >= 4 {
                let prev_ends_sentence = chunks[idx - 1]
                    .last()
                    .is_some_and(|w| ends_strong_punct(&w.text));
                if !prev_ends_sentence {
                    let moved = chunks[idx - 1].pop().expect("len >= 4");
                    chunks[idx].insert(0, moved);
                }
            }
        }
    }

    chunks
}

fn contrasting_ink_for(hex_or_css: &str) -> String {
    let rgba = parse_color_rgba(hex_or_css);
    let luma = 0.2126 * rgba.r + 0.7152 * rgba.g + 0.0722 * rgba.b;
    if luma > 0.45 {
        "#111827".to_string()
    } else {
        "#FFFFFF".to_string()
    }
}

fn build_word_color_track(
    chunk_start: u32,
    w_start: u32,
    w_end: u32,
    base_color: &str,
    active_color: &str,
) -> ColorTrack {
    let mut kfs: Vec<ColorKeyframe> = Vec::with_capacity(3);
    if w_start > chunk_start {
        kfs.push(ColorKeyframe {
            frame: (w_start - 1) as f64,
            color: base_color.to_string(),
            easing: Easing::Step,
        });
    }
    kfs.push(ColorKeyframe {
        frame: w_start as f64,
        color: active_color.to_string(),
        easing: Easing::Step,
    });
    kfs.push(ColorKeyframe {
        frame: w_end as f64,
        color: base_color.to_string(),
        easing: Easing::Step,
    });
    ColorTrack::Keyframes { keyframes: kfs }
}

fn build_word_highlight_progress(chunk_start: u32, w_start: u32, w_end: u32) -> AnimValue {
    let span = w_end.saturating_sub(w_start);
    let mut kfs: Vec<Keyframe> = Vec::with_capacity(4);
    if w_start > chunk_start {
        kfs.push(Keyframe {
            frame: (w_start - 1) as f64,
            value: 0.0,
            easing: Easing::Step,
        });
    }
    if span >= 3 {
        let sweep_end = (w_start as f64 + 2.0).min(w_end as f64 - 0.5);
        kfs.push(Keyframe {
            frame: w_start as f64,
            value: 0.30,
            easing: Easing::EaseOutCubic,
        });
        kfs.push(Keyframe {
            frame: sweep_end,
            value: 1.0,
            easing: Easing::Step,
        });
    } else {
        kfs.push(Keyframe {
            frame: w_start as f64,
            value: 1.0,
            easing: Easing::Step,
        });
    }
    kfs.push(Keyframe {
        frame: w_end as f64,
        value: 0.0,
        easing: Easing::Step,
    });
    AnimValue::Keyframes { keyframes: kfs }
}

fn build_chunk_opacity(chunk_start: u32, chunk_end: u32) -> AnimValue {
    let dur = chunk_end.saturating_sub(chunk_start);
    if dur < 6 {
        return AnimValue::Constant(1.0);
    }
    let fade_in_end = (chunk_start + 3).min(chunk_end - 1);
    let fade_out_start = chunk_end.saturating_sub(2).max(fade_in_end);
    let mut kfs = vec![
        Keyframe {
            frame: chunk_start as f64,
            value: 0.0,
            easing: Easing::EaseOutQuad,
        },
        Keyframe {
            frame: fade_in_end as f64,
            value: 1.0,
            easing: Easing::Linear,
        },
    ];
    if fade_out_start > fade_in_end {
        kfs.push(Keyframe {
            frame: fade_out_start as f64,
            value: 1.0,
            easing: Easing::EaseInQuad,
        });
        kfs.push(Keyframe {
            frame: chunk_end as f64,
            value: 0.0,
            easing: Easing::Linear,
        });
    }
    AnimValue::Keyframes { keyframes: kfs }
}

fn build_chunk_translate_y(chunk_start: u32, chunk_end: u32) -> AnimValue {
    let dur = chunk_end.saturating_sub(chunk_start);
    if dur < 5 {
        return AnimValue::Constant(0.0);
    }
    AnimValue::Keyframes {
        keyframes: vec![
            Keyframe {
                frame: chunk_start as f64,
                value: 6.0,
                easing: Easing::EaseOutCubic,
            },
            Keyframe {
                frame: (chunk_start + 4).min(chunk_end - 1) as f64,
                value: 0.0,
                easing: Easing::Linear,
            },
        ],
    }
}

#[allow(clippy::too_many_arguments)]
fn build_caption_chunk_node(
    scene_id: &str,
    chunk_idx: usize,
    canvas_w: u32,
    chunk_words: &[NormWord],
    chunk_start: u32,
    chunk_end: u32,
    speaker: Option<&str>,
    cfg: &CaptionConfig,
) -> Node {
    let font_size = cfg.font_size.clamp(14.0, 120.0);
    let karaoke_ink = contrasting_ink_for(&cfg.highlight_color);

    // Build per-word RichSpans interleaved with plain spaces so highlight pills hug words cleanly.
    let mut spans: Vec<RichSpan> = Vec::with_capacity(chunk_words.len() * 2);
    let mut prev_start = chunk_start;
    for (i, w) in chunk_words.iter().enumerate() {
        let w_start = w
            .start_frame
            .max(prev_start)
            .min(chunk_end.saturating_sub(1));
        let next_raw = chunk_words
            .get(i + 1)
            .map(|nw| nw.start_frame)
            .unwrap_or(chunk_end);
        let w_end = next_raw.max(w_start.saturating_add(1)).min(chunk_end);
        prev_start = w_start;

        let mut span = RichSpan::plain(w.text.clone());
        match cfg.style {
            CaptionStyle::EditorialKaraoke => {
                span.font_weight = Some(FontWeight::Bold);
                span.color = Some(build_word_color_track(
                    chunk_start,
                    w_start,
                    w_end,
                    &cfg.base_color,
                    &karaoke_ink,
                ));
                span.highlight_color = Some(ColorTrack::Static(cfg.highlight_color.clone()));
                span.highlight_progress = build_word_highlight_progress(chunk_start, w_start, w_end);
                span.highlight_skew_deg = -4.0;
            }
            CaptionStyle::MinimalSubtitle => {
                span.font_weight = Some(FontWeight::Semibold);
                span.color = Some(build_word_color_track(
                    chunk_start,
                    w_start,
                    w_end,
                    &cfg.base_color,
                    &cfg.highlight_color,
                ));
                span.underline_color = Some(ColorTrack::Static(cfg.highlight_color.clone()));
                span.underline_progress = build_word_highlight_progress(chunk_start, w_start, w_end);
                span.underline_thickness = Some((font_size * 0.08).clamp(2.5, 5.0));
            }
            CaptionStyle::CinemaLowerThird => {
                span.font_weight = Some(FontWeight::Semibold);
                span.color = Some(build_word_color_track(
                    chunk_start,
                    w_start,
                    w_end,
                    &cfg.base_color,
                    &cfg.highlight_color,
                ));
                span.underline_color = Some(ColorTrack::Static(cfg.highlight_color.clone()));
                span.underline_progress = build_word_highlight_progress(chunk_start, w_start, w_end);
                span.underline_thickness = Some((font_size * 0.075).clamp(2.0, 4.5));
            }
        }
        spans.push(span);

        if i + 1 < chunk_words.len() {
            let mut sp = RichSpan::plain(" ");
            sp.color = Some(ColorTrack::Static(cfg.base_color.clone()));
            spans.push(sp);
        }
    }

    let (base_weight, align) = match cfg.style {
        CaptionStyle::EditorialKaraoke => (FontWeight::Bold, TextAlign::Center),
        CaptionStyle::MinimalSubtitle => (FontWeight::Semibold, TextAlign::Center),
        CaptionStyle::CinemaLowerThird => (FontWeight::Semibold, TextAlign::Left),
    };

    let side_pad = ((canvas_w as f32) * 0.065).clamp(36.0, 120.0);
    let max_text_w = ((canvas_w as f32) - side_pad * 2.0 - 52.0).max(240.0);

    let rich_node = Node {
        id: Some(format!("{CAPTION_NODE_ID_PREFIX}{scene_id}_{chunk_idx}_text")),
        style: LayoutStyle {
            max_width: Some(Dim::Px(max_text_w)),
            ..LayoutStyle::default()
        },
        transform: TransformSpec::default(),
        opacity: AnimValue::Constant(1.0),
        visible_range: Some([chunk_start, chunk_end]),
        clip_overflow: false,
        kind: NodeKind::RichText(RichTextSpec {
            spans,
            font_family: "sans".to_string(),
            font_weight: base_weight,
            italic: false,
            font_size,
            line_height: 1.24,
            letter_spacing: 0.2,
            color: ColorTrack::Static(cfg.base_color.clone()),
            align,
        }),
    };

    let content_node = match cfg.style {
        CaptionStyle::CinemaLowerThird => {
            let mut text_col_children = Vec::with_capacity(2);
            if let Some(sp) = speaker.map(str::trim).filter(|s| !s.is_empty()) {
                text_col_children.push(Node {
                    id: Some(format!("{CAPTION_NODE_ID_PREFIX}{scene_id}_{chunk_idx}_speaker")),
                    style: LayoutStyle::default(),
                    transform: TransformSpec::default(),
                    opacity: AnimValue::Constant(0.92),
                    visible_range: Some([chunk_start, chunk_end]),
                    clip_overflow: false,
                    kind: NodeKind::Text {
                        text: sp.to_ascii_uppercase(),
                        counter: None,
                        font_family: "mono".to_string(),
                        font_weight: FontWeight::Bold,
                        italic: false,
                        font_size: (font_size * 0.42).clamp(13.0, 22.0),
                        line_height: Some(1.15),
                        letter_spacing: 1.8,
                        color: ColorTrack::Static(cfg.highlight_color.clone()),
                        align: TextAlign::Left,
                        reveal: None,
                    },
                });
            }
            text_col_children.push(rich_node);

            let accent_bar = Node {
                id: Some(format!("{CAPTION_NODE_ID_PREFIX}{scene_id}_{chunk_idx}_accent")),
                style: LayoutStyle {
                    width: Some(Dim::Px(5.0)),
                    align_self: Some(AlignKind::Stretch),
                    ..LayoutStyle::default()
                },
                transform: TransformSpec::default(),
                opacity: AnimValue::Constant(1.0),
                visible_range: Some([chunk_start, chunk_end]),
                clip_overflow: false,
                kind: NodeKind::Rect {
                    fill: Some(ColorTrack::Static(cfg.highlight_color.clone())),
                    gradient: None,
                    stroke: None,
                    stroke_width: 0.0,
                    border_radius: 3.0,
                    dash_array: Vec::new(),
                    shadow: None,
                    children: Vec::new(),
                },
            };

            let text_col = Node {
                id: None,
                style: LayoutStyle {
                    flex_direction: FlexDir::Column,
                    gap: Some(6.0),
                    ..LayoutStyle::default()
                },
                transform: TransformSpec::default(),
                opacity: AnimValue::Constant(1.0),
                visible_range: Some([chunk_start, chunk_end]),
                clip_overflow: false,
                kind: NodeKind::FlexBox {
                    fill: None,
                    gradient: None,
                    stroke: None,
                    stroke_width: 0.0,
                    border_radius: 0.0,
                    shadow: None,
                    children: text_col_children,
                },
            };

            Node {
                id: Some(format!("{CAPTION_NODE_ID_PREFIX}{scene_id}_{chunk_idx}_card")),
                style: LayoutStyle {
                    flex_direction: FlexDir::Row,
                    align_items: Some(AlignKind::Stretch),
                    gap: Some(16.0),
                    padding: Some(Edges::Axis(if cfg.bg_pill { [14.0, 22.0] } else { [6.0, 10.0] })),
                    ..LayoutStyle::default()
                },
                transform: TransformSpec::default(),
                opacity: AnimValue::Constant(1.0),
                visible_range: Some([chunk_start, chunk_end]),
                clip_overflow: false,
                kind: NodeKind::FlexBox {
                    fill: cfg
                        .bg_pill
                        .then(|| ColorTrack::Static("#0B101BD9".to_string())),
                    gradient: None,
                    stroke: cfg
                        .bg_pill
                        .then(|| ColorTrack::Static("#FFFFFF1F".to_string())),
                    stroke_width: if cfg.bg_pill { 1.0 } else { 0.0 },
                    border_radius: 10.0,
                    shadow: cfg.bg_pill.then(|| DropShadow {
                        offset_x: 0.0,
                        offset_y: 8.0,
                        blur: 18.0,
                        color: ColorTrack::Static("#00000088".to_string()),
                    }),
                    children: vec![accent_bar, text_col],
                },
            }
        }
        CaptionStyle::EditorialKaraoke | CaptionStyle::MinimalSubtitle => {
            if cfg.bg_pill {
                let (fill_hex, radius, pad) = match cfg.style {
                    CaptionStyle::EditorialKaraoke => ("#0A0E17CC", 16.0, [14.0, 26.0]),
                    CaptionStyle::MinimalSubtitle => ("#0A0E17A8", 10.0, [10.0, 20.0]),
                    CaptionStyle::CinemaLowerThird => unreachable!(),
                };
                Node {
                    id: Some(format!("{CAPTION_NODE_ID_PREFIX}{scene_id}_{chunk_idx}_pill")),
                    style: LayoutStyle {
                        flex_direction: FlexDir::Row,
                        justify_content: Some(JustifyKind::Center),
                        align_items: Some(AlignKind::Center),
                        padding: Some(Edges::Axis(pad)),
                        ..LayoutStyle::default()
                    },
                    transform: TransformSpec::default(),
                    opacity: AnimValue::Constant(1.0),
                    visible_range: Some([chunk_start, chunk_end]),
                    clip_overflow: false,
                    kind: NodeKind::FlexBox {
                        fill: Some(ColorTrack::Static(fill_hex.to_string())),
                        gradient: None,
                        stroke: Some(ColorTrack::Static("#FFFFFF1A".to_string())),
                        stroke_width: 1.0,
                        border_radius: radius,
                        shadow: Some(DropShadow {
                            offset_x: 0.0,
                            offset_y: 8.0,
                            blur: 20.0,
                            color: ColorTrack::Static("#00000080".to_string()),
                        }),
                        children: vec![rich_node],
                    },
                }
            } else {
                rich_node
            }
        }
    };

    let outer_align = match cfg.style {
        CaptionStyle::CinemaLowerThird => AlignKind::Start,
        CaptionStyle::EditorialKaraoke | CaptionStyle::MinimalSubtitle => AlignKind::Center,
    };

    Node {
        id: Some(format!("{CAPTION_NODE_ID_PREFIX}{scene_id}_{chunk_idx}")),
        style: LayoutStyle {
            position: PositionKind::Absolute,
            left: Some(Dim::Px(side_pad)),
            right: Some(Dim::Px(side_pad)),
            bottom: Some(Dim::Px(cfg.bottom_margin_px.max(0.0) as f32)),
            flex_direction: FlexDir::Column,
            align_items: Some(outer_align),
            ..LayoutStyle::default()
        },
        transform: TransformSpec {
            translate_y: build_chunk_translate_y(chunk_start, chunk_end),
            ..TransformSpec::default()
        },
        opacity: build_chunk_opacity(chunk_start, chunk_end),
        visible_range: Some([chunk_start, chunk_end]),
        clip_overflow: false,
        kind: NodeKind::FlexBox {
            fill: None,
            gradient: None,
            stroke: None,
            stroke_width: 0.0,
            border_radius: 0.0,
            shadow: None,
            children: vec![content_node],
        },
    }
}

/// Remove previously auto-generated caption overlay nodes from every scene in `film`.
pub fn strip_generated_captions(film: &mut FilmIr) -> usize {
    let mut removed = 0usize;
    for entry in &mut film.scenes {
        let before = entry.scene.nodes.len();
        entry.scene.nodes.retain(|n| {
            !n.id
                .as_deref()
                .is_some_and(|id| id.starts_with(CAPTION_NODE_ID_PREFIX))
        });
        removed += before.saturating_sub(entry.scene.nodes.len());
    }
    removed
}

/// Parse a `timeline.json` string (emitted by `voice_cast.py` or Whisper alignment), group
/// each matching scene's `words[]` into crisp 3–6 word chunks, and inject `visible_range`-gated
/// `RichText` caption overlays with per-word active cue highlighting into `film`.
///
/// Idempotent: any prior auto-generated caption nodes (`vc_caption_*`) in matched scenes are
/// replaced cleanly. Returns the total number of caption chunk nodes injected.
pub fn apply_word_captions_to_film(
    film: &mut FilmIr,
    timeline_json: &str,
    cfg: &CaptionConfig,
) -> Result<usize> {
    let timeline: RawTimeline = serde_json::from_str(timeline_json)
        .context("Failed parsing timeline.json for word-synced captions")?;
    let tl_fps = timeline.fps.unwrap_or(film.fps.max(1)).max(1);

    let mut matched_scene_indices: Vec<bool> = vec![false; film.scenes.len()];
    let mut total_injected = 0usize;

    for raw_scene in &timeline.scenes {
        let target_idx = film
            .scenes
            .iter()
            .enumerate()
            .find(|(i, s)| !matched_scene_indices[*i] && s.id == raw_scene.id)
            .or_else(|| {
                film.scenes.iter().enumerate().find(|(i, s)| {
                    !matched_scene_indices[*i] && s.id.eq_ignore_ascii_case(&raw_scene.id)
                })
            })
            .or_else(|| {
                raw_scene
                    .index
                    .filter(|&idx| idx < film.scenes.len() && !matched_scene_indices[idx])
                    .map(|idx| (idx, &film.scenes[idx]))
            })
            .map(|(i, _)| i);

        let Some(scene_idx) = target_idx else {
            continue;
        };
        matched_scene_indices[scene_idx] = true;

        let entry = &mut film.scenes[scene_idx];
        // Idempotently replace prior caption overlays in this scene
        entry.scene.nodes.retain(|n| {
            !n.id
                .as_deref()
                .is_some_and(|id| id.starts_with(CAPTION_NODE_ID_PREFIX))
        });

        let scene_fps = entry.scene.canvas.fps.max(1);
        let scene_dur = entry.scene.canvas.duration_frames;
        let canvas_w = entry.scene.canvas.width.max(1);
        if scene_dur == 0 {
            continue;
        }

        let norm_words = normalize_scene_words(
            &raw_scene.words,
            tl_fps,
            scene_fps,
            raw_scene.start_frame,
            scene_dur,
        );
        if norm_words.is_empty() {
            continue;
        }

        let chunks = group_words_into_chunks(&norm_words, cfg.max_words_per_chunk);
        if chunks.is_empty() {
            continue;
        }

        let speaker = raw_scene
            .speaker
            .as_deref()
            .or_else(|| entry.scene.meta.as_ref().and_then(|m| m.speaker.as_deref()));
        let hold_frames = ((scene_fps as f64) * 0.45).round().max(4.0) as u32;
        let min_chunk_frames = ((scene_fps as f64) * 0.20).round().max(2.0) as u32;

        let mut prev_chunk_end = 0u32;
        for (c_idx, chunk_words) in chunks.iter().enumerate() {
            let raw_start = chunk_words[0].start_frame;
            let chunk_start = raw_start.max(prev_chunk_end);
            if chunk_start >= scene_dur {
                break;
            }

            let last_word = chunk_words.last().expect("chunk non-empty");
            let natural_end = last_word
                .end_frame_hint
                .unwrap_or_else(|| last_word.start_frame.saturating_add(hold_frames))
                .max(chunk_start.saturating_add(min_chunk_frames))
                .min(scene_dur);

            let chunk_end = if let Some(next_chunk) = chunks.get(c_idx + 1) {
                let next_start = next_chunk[0].start_frame.min(scene_dur);
                if next_start > chunk_start {
                    natural_end.min(next_start).max(chunk_start.saturating_add(1))
                } else {
                    chunk_start.saturating_add(1).min(scene_dur)
                }
            } else {
                natural_end.max(chunk_start.saturating_add(1)).min(scene_dur)
            };

            if chunk_end <= chunk_start {
                continue;
            }
            prev_chunk_end = chunk_end;

            let node = build_caption_chunk_node(
                &entry.id,
                c_idx,
                canvas_w,
                chunk_words,
                chunk_start,
                chunk_end,
                speaker,
                cfg,
            );
            entry.scene.nodes.push(node);
            total_injected += 1;
        }
    }

    Ok(total_injected)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::anim::{eval_anim, eval_color_rgba};
    use crate::fonts::FontLibrary;
    use crate::ir::{CanvasConfig, SceneIr};
    use crate::layout::compute_scene_layout;
    use crate::render::build_frame_scene;
    use crate::timeline::{FilmSceneEntry, TransitionKind};
    use std::collections::HashMap;
    use vello::Scene;

    fn sample_film() -> FilmIr {
        let make_scene = |dur: u32| SceneIr {
            version: 1,
            canvas: CanvasConfig {
                width: 1080,
                height: 1920,
                fps: 30,
                duration_frames: dur,
                bg_color: ColorTrack::Static("#0B101B".to_string()),
            },
            fonts: HashMap::new(),
            meta: None,
            cinema: None,
            shader: None,
            grade: None,
            backdrops: Vec::new(),
            nodes: Vec::new(),
        };
        FilmIr {
            version: 1,
            width: 1080,
            height: 1920,
            fps: 30,
            audio_path: None,
            audio_map: None,
            grade: None,
            scenes: vec![
                FilmSceneEntry {
                    id: "scene_01_intro".to_string(),
                    scene: make_scene(180),
                    overlap_prev_frames: 0,
                    transition: TransitionKind::Cut,
                    audio_transition: None,
                },
                FilmSceneEntry {
                    id: "scene_02_reveal".to_string(),
                    scene: make_scene(150),
                    overlap_prev_frames: 0,
                    transition: TransitionKind::Crossfade,
                    audio_transition: None,
                },
            ],
        }
    }

    fn sample_timeline_json() -> &'static str {
        r#"{
          "fps": 30,
          "width": 1080,
          "height": 1920,
          "voice": "Fish S2 Pro",
          "totalSec": 11.0,
          "totalFrames": 330,
          "scenes": [
            {
              "index": 0,
              "id": "scene_01_intro",
              "speaker": "narrator",
              "startFrame": 0,
              "endFrame": 180,
              "durationInFrames": 180,
              "words": [
                {"w": "In", "t": 0.10, "f": 3},
                {"w": "nineteen", "t": 0.30, "f": 9},
                {"w": "sixty", "t": 0.55, "f": 17},
                {"w": "three,", "t": 0.80, "f": 24},
                {"w": "one", "t": 1.20, "f": 36},
                {"w": "broken", "t": 1.50, "f": 45},
                {"w": "clutch", "t": 1.80, "f": 54},
                {"w": "changed", "t": 2.10, "f": 63},
                {"w": "everything.", "t": 2.45, "f": 74}
              ]
            },
            {
              "index": 1,
              "id": "scene_02_reveal",
              "speaker": "ferruccio",
              "startFrame": 180,
              "endFrame": 330,
              "durationInFrames": 150,
              "words": [
                {"w": "Build", "t": 0.15, "f": 5},
                {"w": "it", "t": 0.35, "f": 11},
                {"w": "better.", "t": 0.60, "f": 18}
              ]
            }
          ]
        }"#
    }

    fn find_rich_texts(node: &Node, out: &mut Vec<(Option<[u32; 2]>, RichTextSpec)>) {
        if let NodeKind::RichText(spec) = &node.kind {
            out.push((node.visible_range, spec.clone()));
        }
        for child in node.children() {
            find_rich_texts(child, out);
        }
    }

    #[test]
    fn apply_word_captions_injects_timed_visible_range_and_active_word_highlights() {
        let mut film = sample_film();
        let cfg = CaptionConfig {
            style: CaptionStyle::EditorialKaraoke,
            max_words_per_chunk: 5,
            font_size: 46.0,
            bottom_margin_px: 130.0,
            highlight_color: "#FFE24A".to_string(),
            base_color: "#F8FAFC".to_string(),
            bg_pill: true,
        };

        let injected = apply_word_captions_to_film(&mut film, sample_timeline_json(), &cfg)
            .expect("apply word captions");
        // Scene 1: "In nineteen sixty three," (4 words, comma break) + "one broken clutch changed everything." (5 words) = 2 chunks
        // Scene 2: "Build it better." (3 words) = 1 chunk
        assert_eq!(injected, 3, "expected 3 caption chunks across 2 scenes");
        assert_eq!(film.scenes[0].scene.nodes.len(), 2);
        assert_eq!(film.scenes[1].scene.nodes.len(), 1);

        // Verify non-overlapping visible_ranges on Scene 1 chunks
        let r0 = film.scenes[0].scene.nodes[0].visible_range.expect("chunk 0 visible_range");
        let r1 = film.scenes[0].scene.nodes[1].visible_range.expect("chunk 1 visible_range");
        assert_eq!(r0, [3, 36]);
        assert_eq!(r1[0], 36);
        assert!(r1[1] > 74 && r1[1] <= 180);
        assert!(r0[1] <= r1[0], "caption chunks must not overlap");

        // Inspect inner RichText spans of Scene 1 chunk 0:
        // spans: ["In", " ", "nineteen", " ", "sixty", " ", "three,"]
        let mut rich_nodes = Vec::new();
        find_rich_texts(&film.scenes[0].scene.nodes[0], &mut rich_nodes);
        assert_eq!(rich_nodes.len(), 1);
        let (rt_range, spec) = &rich_nodes[0];
        assert_eq!(*rt_range, Some([3, 36]));
        assert_eq!(spec.spans.len(), 7);
        assert_eq!(spec.spans[0].text, "In");
        assert_eq!(spec.spans[2].text, "nineteen");
        assert_eq!(spec.spans[4].text, "sixty");
        assert_eq!(spec.spans[6].text, "three,");

        // At frame 11 (during "nineteen" [9, 17)):
        // - "In" highlight progress must be 0.0
        // - "nineteen" highlight progress must be 1.0 (swept in)
        // - "sixty" highlight progress must be 0.0
        assert!(eval_anim(&spec.spans[0].highlight_progress, 11.0, 30.0) < 0.01);
        assert!(eval_anim(&spec.spans[2].highlight_progress, 11.0, 30.0) > 0.99);
        assert!(eval_anim(&spec.spans[4].highlight_progress, 11.0, 30.0) < 0.01);

        // Active word color switches to dark contrasting ink (#111827) on bright yellow pill,
        // while inactive word stays light base_color (#F8FAFC)
        let active_col = eval_color_rgba(spec.spans[2].color.as_ref().unwrap(), 11.0);
        let inactive_col = eval_color_rgba(spec.spans[4].color.as_ref().unwrap(), 11.0);
        assert!(active_col.r < 0.2, "expected dark contrast ink on yellow highlight, got {active_col:?}");
        assert!(inactive_col.r > 0.9, "expected light base color for inactive word, got {inactive_col:?}");

        // Re-running is idempotent (replaces instead of duplicating)
        let injected2 = apply_word_captions_to_film(&mut film, sample_timeline_json(), &cfg)
            .expect("re-apply captions");
        assert_eq!(injected2, 3);
        assert_eq!(film.scenes[0].scene.nodes.len(), 2);

        // Verify layout + Vello scene encoding succeeds cleanly on captioned scene
        let mut fonts = FontLibrary::new(HashMap::new());
        let mut scene = Scene::new();
        let boxes = compute_scene_layout(&film.scenes[0].scene, &mut fonts, 11.0)
            .expect("layout captioned scene");
        assert!(!boxes.is_empty());
        build_frame_scene(&film.scenes[0].scene, &mut fonts, 11, &mut scene)
            .expect("render captioned frame");
        assert!(!scene.encoding().is_empty());
    }

    #[test]
    fn minimal_subtitle_and_cinema_lower_third_styles_build_and_layout() {
        for style in [CaptionStyle::MinimalSubtitle, CaptionStyle::CinemaLowerThird] {
            let mut film = sample_film();
            let cfg = CaptionConfig {
                style,
                max_words_per_chunk: 4,
                font_size: 40.0,
                bottom_margin_px: 100.0,
                highlight_color: "#38BDF8".to_string(),
                base_color: "#FFFFFF".to_string(),
                bg_pill: true,
            };
            let n = apply_word_captions_to_film(&mut film, sample_timeline_json(), &cfg)
                .expect("apply captions");
            assert!(n >= 3);

            let mut rich_nodes = Vec::new();
            find_rich_texts(&film.scenes[1].scene.nodes[0], &mut rich_nodes);
            assert_eq!(rich_nodes.len(), 1);
            // Active word at frame 12 ("it" [11, 18)) uses highlight_color (#38BDF8 -> blue > red)
            let it_span = &rich_nodes[0].1.spans[2];
            let col = eval_color_rgba(it_span.color.as_ref().unwrap(), 12.0);
            assert!(col.b > col.r + 0.3, "expected cyan highlight_color at frame 12, got {col:?}");

            let mut fonts = FontLibrary::new(HashMap::new());
            let mut scene = Scene::new();
            build_frame_scene(&film.scenes[1].scene, &mut fonts, 12, &mut scene)
                .expect("render styled caption");
            assert!(!scene.encoding().is_empty());
        }
    }
}
