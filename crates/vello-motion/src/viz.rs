use crate::anim::{RgbaF32, eval_anim, eval_color, eval_color_rgba, eval_spring};
use crate::fonts::{FontLibrary, LoadedFont};
use crate::ir::{AnimValue, ColorTrack, FontWeight, SpringConfig, TextAlign};
use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};
use skrifa::instance::{LocationRef, Size};
use skrifa::{FontRef, MetadataProvider};
use std::f64::consts::FRAC_PI_2;
use vello::kurbo::{Affine, BezPath, Cap, Circle, Join, Point, Rect, RoundedRect, Stroke};
use vello::peniko::{Color, Fill, Gradient};
use vello::{Glyph, Scene};

// ---------------------------------------------------------------------------
// Serde Default Helpers
// ---------------------------------------------------------------------------

fn default_one() -> AnimValue {
    AnimValue::Constant(1.0)
}

fn default_zero() -> AnimValue {
    AnimValue::Constant(0.0)
}

fn default_true() -> bool {
    true
}

fn default_sans_family() -> String {
    "sans".to_string()
}

fn default_mono_family() -> String {
    "mono".to_string()
}

fn default_rich_font_size() -> f64 {
    36.0
}

fn default_rich_line_height() -> f64 {
    1.28
}

fn default_highlight_skew() -> f64 {
    -7.0
}

fn default_dark_ink() -> ColorTrack {
    ColorTrack::Static("#151821".to_string())
}

fn default_stamp_color() -> ColorTrack {
    ColorTrack::Static("#DC2626".to_string())
}

fn default_stamp_rotate_deg() -> f64 {
    -6.0
}

fn default_stamp_font_size() -> f64 {
    26.0
}

fn default_stamp_border_width() -> f64 {
    4.0
}

fn default_stamp_weight() -> FontWeight {
    FontWeight::Extrabold
}

fn default_stamp_letter_spacing() -> f64 {
    2.2
}

fn default_stamp_pad_x() -> f64 {
    22.0
}

fn default_stamp_pad_y() -> f64 {
    11.0
}

fn default_stamp_radius() -> f64 {
    8.0
}

fn default_stamp_initial_scale() -> f64 {
    1.85
}

fn default_stamp_stiffness() -> f64 {
    320.0
}

fn default_stamp_damping() -> f64 {
    20.0
}

fn default_matrix_rows() -> usize {
    16
}

fn default_matrix_cols() -> usize {
    16
}

fn default_matrix_gap() -> f64 {
    4.0
}

fn default_matrix_radius() -> f64 {
    4.0
}

fn default_bit_zero_color() -> ColorTrack {
    ColorTrack::Static("#111B2E".to_string())
}

fn default_bit_one_color() -> ColorTrack {
    ColorTrack::Static("#1D3557".to_string())
}

fn default_bit_flip_to_one_color() -> ColorTrack {
    ColorTrack::Static("#10B981".to_string())
}

fn default_bit_flip_to_zero_color() -> ColorTrack {
    ColorTrack::Static("#FB7185".to_string())
}

fn default_bit_text_color() -> ColorTrack {
    ColorTrack::Static("#E2E8F0".to_string())
}

fn default_bit_readout_color() -> ColorTrack {
    ColorTrack::Static("#F8FAFC".to_string())
}

fn default_curve_stroke_width() -> f64 {
    3.5
}

fn default_x_min_exp() -> i32 {
    4
}

fn default_x_max_exp() -> i32 {
    13
}

fn default_y_min_exp() -> i32 {
    0
}

fn default_y_max_exp() -> i32 {
    9
}

fn default_plot_bg() -> Option<ColorTrack> {
    Some(ColorTrack::Static("#0A1628E6".to_string()))
}

fn default_plot_grid_color() -> ColorTrack {
    ColorTrack::Static("#223B5E".to_string())
}

fn default_plot_minor_grid_color() -> ColorTrack {
    ColorTrack::Static("#152742".to_string())
}

fn default_plot_axis_color() -> ColorTrack {
    ColorTrack::Static("#7DA2CE".to_string())
}

fn default_plot_text_color() -> ColorTrack {
    ColorTrack::Static("#CBD5E1".to_string())
}

fn default_plot_radius() -> f64 {
    14.0
}

// ===========================================================================
// 1. Rich Inline Typography (`RichSpan`, `RichTextSpec`, `draw_rich_text`)
// ===========================================================================

/// A styled inline run within a [`RichTextSpec`], supporting Vox skewed marker
/// highlights, animated editorial underlines, and animated strikethroughs.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RichSpan {
    pub text: String,
    #[serde(default)]
    pub font_family: Option<String>,
    #[serde(default)]
    pub font_weight: Option<FontWeight>,
    #[serde(default)]
    pub italic: Option<bool>,
    #[serde(default)]
    pub font_size: Option<f64>,
    #[serde(default)]
    pub letter_spacing: Option<f64>,
    #[serde(default)]
    pub color: Option<ColorTrack>,
    #[serde(default)]
    pub highlight_color: Option<ColorTrack>,
    #[serde(default = "default_one")]
    pub highlight_progress: AnimValue,
    #[serde(default = "default_highlight_skew")]
    pub highlight_skew_deg: f64,
    #[serde(default)]
    pub underline_color: Option<ColorTrack>,
    #[serde(default = "default_one")]
    pub underline_progress: AnimValue,
    #[serde(default)]
    pub underline_thickness: Option<f64>,
    #[serde(default)]
    pub strike_color: Option<ColorTrack>,
    #[serde(default = "default_one")]
    pub strike_progress: AnimValue,
    #[serde(default)]
    pub strike_thickness: Option<f64>,
}

impl RichSpan {
    /// Construct a plain unstyled span inheriting defaults from [`RichTextSpec`].
    pub fn plain(text: impl Into<String>) -> Self {
        Self {
            text: text.into(),
            font_family: None,
            font_weight: None,
            italic: None,
            font_size: None,
            letter_spacing: None,
            color: None,
            highlight_color: None,
            highlight_progress: default_one(),
            highlight_skew_deg: default_highlight_skew(),
            underline_color: None,
            underline_progress: default_one(),
            underline_thickness: None,
            strike_color: None,
            strike_progress: default_one(),
            strike_thickness: None,
        }
    }
}

/// Declarative rich inline typography block with exact Skrifa metrics,
/// word wrapping across span boundaries, and multi-line alignment.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RichTextSpec {
    pub spans: Vec<RichSpan>,
    #[serde(default = "default_sans_family")]
    pub font_family: String,
    #[serde(default)]
    pub font_weight: FontWeight,
    #[serde(default)]
    pub italic: bool,
    #[serde(default = "default_rich_font_size")]
    pub font_size: f64,
    #[serde(default = "default_rich_line_height")]
    pub line_height: f64,
    #[serde(default)]
    pub letter_spacing: f64,
    #[serde(default = "default_dark_ink")]
    pub color: ColorTrack,
    #[serde(default)]
    pub align: TextAlign,
}

#[derive(Clone)]
struct ResolvedSpanFont {
    loaded: LoadedFont,
    font_size: f64,
    letter_spacing: f64,
    ascent: f64,
    descent: f64,
    cap_height: f64,
    line_height: f64,
}

#[derive(Clone)]
struct ShapedFragment {
    span_idx: usize,
    glyphs: Vec<Glyph>,
    width: f64,
}

enum InlineAtom {
    Newline,
    Space(ShapedFragment),
    WordPart(ShapedFragment),
}

struct PlacedRun {
    span_idx: usize,
    x0: f64,
    width: f64,
    glyphs: Vec<Glyph>,
    loaded: LoadedFont,
    font_size: f64,
    ascent: f64,
    descent: f64,
    cap_height: f64,
}

struct PlacedRichLine {
    runs: Vec<PlacedRun>,
    baseline_y: f64,
}

struct RichLayout {
    lines: Vec<PlacedRichLine>,
    span_total_widths: Vec<f64>,
    width: f64,
    height: f64,
}

fn shape_fragment_for_font(
    loaded: &LoadedFont,
    font_size: f64,
    letter_spacing: f64,
    text: &str,
) -> Result<(Vec<Glyph>, f64)> {
    let font_ref = FontRef::from_index(loaded.data.data.as_ref(), loaded.data.index)
        .context("Failed to create Skrifa FontRef for rich text span")?;
    let size = Size::new(font_size as f32);
    let loc = LocationRef::default();
    let charmap = font_ref.charmap();
    let glyph_metrics = font_ref.glyph_metrics(size, loc);

    let mut pen_x = 0.0_f64;
    let mut glyphs = Vec::with_capacity(text.len());
    for ch in text.chars() {
        let gid = charmap.map(ch).unwrap_or_default();
        let adv = glyph_metrics.advance_width(gid).unwrap_or(0.0) as f64;
        glyphs.push(Glyph {
            id: gid.to_u32(),
            x: pen_x as f32,
            y: 0.0,
        });
        pen_x += adv + letter_spacing;
    }
    Ok((glyphs, pen_x))
}

fn layout_rich_text(
    fonts: &mut FontLibrary,
    spec: &RichTextSpec,
    max_width: Option<f64>,
) -> Result<RichLayout> {
    if spec.spans.is_empty() {
        return Ok(RichLayout {
            lines: Vec::new(),
            span_total_widths: Vec::new(),
            width: 0.0,
            height: 0.0,
        });
    }

    // 1. Resolve fonts & metrics once per span
    let mut span_fonts = Vec::with_capacity(spec.spans.len());
    for span in &spec.spans {
        let family = span.font_family.as_deref().unwrap_or(&spec.font_family);
        let weight = span.font_weight.unwrap_or(spec.font_weight);
        let italic = span.italic.unwrap_or(spec.italic);
        let font_size = span.font_size.unwrap_or(spec.font_size).max(1.0);
        let letter_spacing = span.letter_spacing.unwrap_or(spec.letter_spacing);

        let loaded = fonts.resolve(family, weight, italic)?;
        let font_ref = FontRef::from_index(loaded.data.data.as_ref(), loaded.data.index)
            .context("Failed to parse font for RichSpan")?;
        let metrics = font_ref.metrics(Size::new(font_size as f32), LocationRef::default());
        let ascent = metrics.ascent as f64;
        let descent = (-metrics.descent).max(0.0) as f64;
        let cap_height = metrics
            .cap_height
            .map(|v| v as f64)
            .unwrap_or(ascent * 0.72);
        let line_height = (font_size * spec.line_height).max(ascent + descent);

        span_fonts.push(ResolvedSpanFont {
            loaded,
            font_size,
            letter_spacing,
            ascent,
            descent,
            cap_height,
            line_height,
        });
    }

    // 2. Tokenize spans into newlines, spaces, and non-whitespace word parts
    let mut atoms: Vec<InlineAtom> = Vec::new();
    for (span_idx, span) in spec.spans.iter().enumerate() {
        let sf = &span_fonts[span_idx];
        let mut chars = span.text.char_indices().peekable();
        while let Some((start_byte, ch)) = chars.next() {
            if ch == '\n' {
                atoms.push(InlineAtom::Newline);
            } else if ch == '\r' {
                continue;
            } else if ch.is_whitespace() {
                let mut end_byte = start_byte + ch.len_utf8();
                while let Some(&(idx, next_ch)) = chars.peek() {
                    if next_ch != '\n' && next_ch != '\r' && next_ch.is_whitespace() {
                        end_byte = idx + next_ch.len_utf8();
                        chars.next();
                    } else {
                        break;
                    }
                }
                let slice = &span.text[start_byte..end_byte];
                let (glyphs, width) =
                    shape_fragment_for_font(&sf.loaded, sf.font_size, sf.letter_spacing, slice)?;
                atoms.push(InlineAtom::Space(ShapedFragment {
                    span_idx,
                    glyphs,
                    width,
                }));
            } else {
                let mut end_byte = start_byte + ch.len_utf8();
                while let Some(&(idx, next_ch)) = chars.peek() {
                    if !next_ch.is_whitespace() {
                        end_byte = idx + next_ch.len_utf8();
                        chars.next();
                    } else {
                        break;
                    }
                }
                let slice = &span.text[start_byte..end_byte];
                let (glyphs, width) =
                    shape_fragment_for_font(&sf.loaded, sf.font_size, sf.letter_spacing, slice)?;
                atoms.push(InlineAtom::WordPart(ShapedFragment {
                    span_idx,
                    glyphs,
                    width,
                }));
            }
        }
    }

    // 3. Group adjacent WordParts across span boundaries into sticky WordClusters
    //    so trailing punctuation (e.g. `,` or `.`) never orphans onto the next line.
    let wrap_limit = max_width.filter(|w| w.is_finite() && *w > 0.5);

    struct RawLine {
        fragments: Vec<(ShapedFragment, bool)>, // (frag, is_space)
        width: f64,
    }

    let mut raw_lines: Vec<RawLine> = Vec::new();
    let mut cur_line = RawLine {
        fragments: Vec::new(),
        width: 0.0,
    };
    let mut pending_spaces: Vec<ShapedFragment> = Vec::new();
    let mut pending_space_w = 0.0_f64;

    let mut idx = 0usize;
    while idx < atoms.len() {
        match &atoms[idx] {
            InlineAtom::Newline => {
                raw_lines.push(cur_line);
                cur_line = RawLine {
                    fragments: Vec::new(),
                    width: 0.0,
                };
                pending_spaces.clear();
                pending_space_w = 0.0;
                idx += 1;
            }
            InlineAtom::Space(frag) => {
                if !cur_line.fragments.is_empty() {
                    pending_space_w += frag.width;
                    pending_spaces.push(frag.clone());
                }
                idx += 1;
            }
            InlineAtom::WordPart(_) => {
                // Collect consecutive WordParts into a sticky cluster
                let mut cluster: Vec<ShapedFragment> = Vec::new();
                let mut cluster_w = 0.0_f64;
                while idx < atoms.len() {
                    if let InlineAtom::WordPart(frag) = &atoms[idx] {
                        cluster_w += frag.width;
                        cluster.push(frag.clone());
                        idx += 1;
                    } else {
                        break;
                    }
                }

                let wraps = if let Some(limit) = wrap_limit {
                    !cur_line.fragments.is_empty()
                        && (cur_line.width + pending_space_w + cluster_w) > limit + 0.5
                } else {
                    false
                };

                if wraps {
                    raw_lines.push(cur_line);
                    cur_line = RawLine {
                        fragments: Vec::new(),
                        width: 0.0,
                    };
                    pending_spaces.clear();
                    pending_space_w = 0.0;
                } else if !pending_spaces.is_empty() {
                    for sp in pending_spaces.drain(..) {
                        cur_line.width += sp.width;
                        cur_line.fragments.push((sp, true));
                    }
                    pending_space_w = 0.0;
                }

                for frag in cluster {
                    cur_line.width += frag.width;
                    cur_line.fragments.push((frag, false));
                }
            }
        }
    }

    if !cur_line.fragments.is_empty() || raw_lines.is_empty() {
        raw_lines.push(cur_line);
    }

    // 4. Compute line alignment, merged per-span PlacedRuns, and total span widths
    let max_line_w = raw_lines
        .iter()
        .map(|l| l.width)
        .fold(0.0_f64, f64::max);
    let container_w = wrap_limit.map(|w| w.max(max_line_w)).unwrap_or(max_line_w);

    let default_sf = &span_fonts[0];
    let mut placed_lines = Vec::with_capacity(raw_lines.len());
    let mut span_total_widths = vec![0.0_f64; spec.spans.len()];
    let mut y_cursor = 0.0_f64;

    for raw in raw_lines {
        let mut line_ascent = 0.0_f64;
        let mut line_descent = 0.0_f64;
        let mut line_h = 0.0_f64;

        if raw.fragments.is_empty() {
            line_ascent = default_sf.ascent;
            line_descent = default_sf.descent;
            line_h = default_sf.line_height;
        } else {
            for (frag, _) in &raw.fragments {
                let sf = &span_fonts[frag.span_idx];
                line_ascent = line_ascent.max(sf.ascent);
                line_descent = line_descent.max(sf.descent);
                line_h = line_h.max(sf.line_height);
            }
        }

        let leading_pad = ((line_h - (line_ascent + line_descent)) * 0.5).max(0.0);
        let baseline_y = y_cursor + leading_pad + line_ascent;
        let x_offset = match spec.align {
            TextAlign::Left => 0.0,
            TextAlign::Center => ((container_w - raw.width) * 0.5).max(0.0),
            TextAlign::Right => (container_w - raw.width).max(0.0),
        };

        let mut runs: Vec<PlacedRun> = Vec::new();
        let mut pen_x = x_offset;

        for (frag, _) in raw.fragments {
            let sf = &span_fonts[frag.span_idx];
            if let Some(last) = runs.last_mut()
                && last.span_idx == frag.span_idx
            {
                let local_offset = (pen_x - last.x0) as f32;
                for mut g in frag.glyphs {
                    g.x += local_offset;
                    last.glyphs.push(g);
                }
                last.width += frag.width;
            } else {
                runs.push(PlacedRun {
                    span_idx: frag.span_idx,
                    x0: pen_x,
                    width: frag.width,
                    glyphs: frag.glyphs,
                    loaded: sf.loaded.clone(),
                    font_size: sf.font_size,
                    ascent: sf.ascent,
                    descent: sf.descent,
                    cap_height: sf.cap_height,
                });
            }
            pen_x += frag.width;
        }

        for run in &runs {
            span_total_widths[run.span_idx] += run.width;
        }

        placed_lines.push(PlacedRichLine { runs, baseline_y });
        y_cursor += line_h;
    }

    Ok(RichLayout {
        lines: placed_lines,
        span_total_widths,
        width: max_line_w,
        height: y_cursor,
    })
}

/// Measure the intrinsic `(width, height)` of a [`RichTextSpec`] for Taffy Flexbox layout.
pub fn measure_rich_text(
    fonts: &mut FontLibrary,
    spec: &RichTextSpec,
    max_width: Option<f64>,
) -> Result<(f64, f64)> {
    let layout = layout_rich_text(fonts, spec, max_width)?;
    Ok((layout.width, layout.height))
}

/// Draw rich inline typography with Vox highlights, underlines, and strikethroughs.
pub fn draw_rich_text(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    rect: Rect,
    spec: &RichTextSpec,
    frame: f64,
    fps: f64,
) -> Result<()> {
    draw_rich_text_with_xform(scene, fonts, Affine::IDENTITY, rect, spec, frame, fps, 1.0)
}

/// Transform- and opacity-aware variant of [`draw_rich_text`] for node tree composition.
#[allow(clippy::too_many_arguments)]
pub fn draw_rich_text_with_xform(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    rect: Rect,
    spec: &RichTextSpec,
    frame: f64,
    fps: f64,
    alpha: f32,
) -> Result<()> {
    if alpha <= 1e-4 || spec.spans.is_empty() {
        return Ok(());
    }

    let wrap_w = if rect.width() > 0.5 {
        Some(rect.width())
    } else {
        None
    };
    let layout = layout_rich_text(fonts, spec, wrap_w)?;

    // Track progressive horizontal sweep budget across wrapped runs of the same span
    let span_count = spec.spans.len();
    let mut hl_consumed = vec![0.0_f64; span_count];
    let mut ul_consumed = vec![0.0_f64; span_count];
    let mut st_consumed = vec![0.0_f64; span_count];

    let hl_budgets: Vec<f64> = spec
        .spans
        .iter()
        .enumerate()
        .map(|(i, s)| eval_anim(&s.highlight_progress, frame, fps).clamp(0.0, 1.0) * layout.span_total_widths[i])
        .collect();
    let ul_budgets: Vec<f64> = spec
        .spans
        .iter()
        .enumerate()
        .map(|(i, s)| eval_anim(&s.underline_progress, frame, fps).clamp(0.0, 1.0) * layout.span_total_widths[i])
        .collect();
    let st_budgets: Vec<f64> = spec
        .spans
        .iter()
        .enumerate()
        .map(|(i, s)| eval_anim(&s.strike_progress, frame, fps).clamp(0.0, 1.0) * layout.span_total_widths[i])
        .collect();

    // Pass 1: Vox skewed marker highlight sweeps behind all glyphs
    for line in &layout.lines {
        for run in &line.runs {
            let span = &spec.spans[run.span_idx];
            if let Some(hl_track) = &span.highlight_color {
                let remaining = (hl_budgets[run.span_idx] - hl_consumed[run.span_idx]).max(0.0);
                let sweep_w = remaining.min(run.width);
                if sweep_w > 0.5 {
                    let pad_x = (run.font_size * 0.16).clamp(4.0, 12.0);
                    let top_y = rect.y0 + line.baseline_y - run.ascent * 0.94;
                    let bot_y = rect.y0 + line.baseline_y + run.descent * 0.62;
                    let rx0 = rect.x0 + run.x0 - pad_x;
                    let rx1 = rect.x0 + run.x0 + sweep_w + pad_x * (sweep_w / run.width.max(1.0));
                    let radius = (run.font_size * 0.14).clamp(3.0, 8.0);
                    let hl_rect = RoundedRect::from_rect(Rect::new(rx0, top_y, rx1, bot_y), radius);
                    let mid_y = (top_y + bot_y) * 0.5;
                    let skew_x = span.highlight_skew_deg.to_radians().tan();
                    let skew_xform = xform
                        * Affine::translate((rx0, mid_y))
                        * Affine::new([1.0, 0.0, skew_x, 1.0, 0.0, 0.0])
                        * Affine::translate((-rx0, -mid_y));
                    let hl_col = eval_color(hl_track, frame, alpha);
                    scene.fill(Fill::NonZero, skew_xform, hl_col, None, &hl_rect);
                }
            }
            hl_consumed[run.span_idx] += run.width;
        }
    }

    // Pass 2: Crisp vector glyphs
    for line in &layout.lines {
        for run in &line.runs {
            if run.glyphs.is_empty() {
                continue;
            }
            let span = &spec.spans[run.span_idx];
            let col_track = span.color.as_ref().unwrap_or(&spec.color);
            let col = eval_color(col_track, frame, alpha);
            let run_xform = xform * Affine::translate((rect.x0 + run.x0, rect.y0 + line.baseline_y));
            scene
                .draw_glyphs(&run.loaded.data)
                .font_size(run.font_size as f32)
                .transform(run_xform)
                .brush(col)
                .hint(false)
                .draw(Fill::NonZero, run.glyphs.iter().copied());
        }
    }

    // Pass 3: Animated editorial underlines
    for line in &layout.lines {
        for run in &line.runs {
            let span = &spec.spans[run.span_idx];
            if let Some(ul_track) = &span.underline_color {
                let remaining = (ul_budgets[run.span_idx] - ul_consumed[run.span_idx]).max(0.0);
                let sweep_w = remaining.min(run.width);
                if sweep_w > 0.5 {
                    let thickness = span
                        .underline_thickness
                        .unwrap_or((run.font_size * 0.095).clamp(2.2, 8.0));
                    let y_ul = rect.y0
                        + line.baseline_y
                        + (run.descent * 0.45).max(thickness * 0.95);
                    let mut path = BezPath::new();
                    path.move_to((rect.x0 + run.x0, y_ul));
                    path.line_to((rect.x0 + run.x0 + sweep_w, y_ul));
                    let col = eval_color(ul_track, frame, alpha);
                    scene.stroke(
                        &Stroke::new(thickness).with_caps(Cap::Round),
                        xform,
                        col,
                        None,
                        &path,
                    );
                }
            }
            ul_consumed[run.span_idx] += run.width;
        }
    }

    // Pass 4: Animated editorial strikethroughs
    for line in &layout.lines {
        for run in &line.runs {
            let span = &spec.spans[run.span_idx];
            if let Some(st_track) = &span.strike_color {
                let remaining = (st_budgets[run.span_idx] - st_consumed[run.span_idx]).max(0.0);
                let sweep_w = remaining.min(run.width);
                if sweep_w > 0.5 {
                    let thickness = span
                        .strike_thickness
                        .unwrap_or((run.font_size * 0.088).clamp(2.2, 7.5));
                    let overhang = (run.font_size * 0.06).min(4.5);
                    let y_st = rect.y0 + line.baseline_y - run.cap_height * 0.37;
                    let frac = (sweep_w / run.width.max(1.0)).clamp(0.0, 1.0);
                    let x_start = rect.x0 + run.x0 - overhang;
                    let x_end = x_start + (run.width + overhang * 2.0) * frac;
                    let mut path = BezPath::new();
                    path.move_to((x_start, y_st));
                    path.line_to((x_end, y_st));
                    let col = eval_color(st_track, frame, alpha);
                    scene.stroke(
                        &Stroke::new(thickness).with_caps(Cap::Round),
                        xform,
                        col,
                        None,
                        &path,
                    );
                }
            }
            st_consumed[run.span_idx] += run.width;
        }
    }

    Ok(())
}

// ===========================================================================
// 2. Animated Rubber Stamp Slam (`StampSlamSpec`, `draw_stamp_slam`)
// ===========================================================================

/// Editorial rubber stamp that slams onto the canvas with a damped spring
/// `1.85 -> 1.0` scale impulse and clean center-pivot rotation.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StampSlamSpec {
    pub text: String,
    #[serde(default)]
    pub start_frame: f64,
    #[serde(default = "default_stamp_color")]
    pub color: ColorTrack,
    #[serde(default)]
    pub bg_color: Option<ColorTrack>,
    #[serde(default = "default_stamp_rotate_deg")]
    pub rotate_deg: f64,
    #[serde(default = "default_stamp_font_size")]
    pub font_size: f64,
    #[serde(default = "default_stamp_border_width")]
    pub border_width: f64,
    #[serde(default = "default_mono_family")]
    pub font_family: String,
    #[serde(default = "default_stamp_weight")]
    pub font_weight: FontWeight,
    #[serde(default = "default_stamp_letter_spacing")]
    pub letter_spacing: f64,
    #[serde(default = "default_stamp_pad_x")]
    pub pad_x: f64,
    #[serde(default = "default_stamp_pad_y")]
    pub pad_y: f64,
    #[serde(default = "default_stamp_radius")]
    pub border_radius: f64,
    #[serde(default = "default_stamp_initial_scale")]
    pub initial_scale: f64,
    #[serde(default = "default_stamp_stiffness")]
    pub stiffness: f64,
    #[serde(default = "default_stamp_damping")]
    pub damping: f64,
}

/// Measure intrinsic unrotated `(width, height)` of a [`StampSlamSpec`] for Taffy layout.
pub fn measure_stamp_slam(fonts: &mut FontLibrary, spec: &StampSlamSpec) -> Result<(f64, f64)> {
    let (_, _, text_w, cap_h) = fonts.shape_single_line_origin(
        &spec.text,
        &spec.font_family,
        spec.font_weight,
        false,
        spec.font_size,
        spec.letter_spacing,
    )?;
    let w = text_w + spec.pad_x * 2.0 + spec.border_width * 2.0;
    let h = (cap_h * 1.48).max(spec.font_size * 1.15) + spec.pad_y * 2.0 + spec.border_width * 2.0;
    Ok((w, h))
}

/// Draw an animated rubber stamp slamming onto the canvas with spring scale `1.85 -> 1.0`.
pub fn draw_stamp_slam(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    rect: Rect,
    spec: &StampSlamSpec,
    frame: f64,
    fps: f64,
) -> Result<()> {
    draw_stamp_slam_with_xform(scene, fonts, Affine::IDENTITY, rect, spec, frame, fps, 1.0)
}

/// Transform- and opacity-aware variant of [`draw_stamp_slam`].
#[allow(clippy::too_many_arguments)]
pub fn draw_stamp_slam_with_xform(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    rect: Rect,
    spec: &StampSlamSpec,
    frame: f64,
    fps: f64,
    alpha: f32,
) -> Result<()> {
    if alpha <= 1e-4 || frame < spec.start_frame || spec.text.is_empty() {
        return Ok(());
    }

    let elapsed = frame - spec.start_frame;
    let slam_alpha = ((elapsed + 0.5) / 3.0).clamp(0.0, 1.0) as f32 * alpha;
    if slam_alpha <= 1e-4 {
        return Ok(());
    }

    let spring_cfg = SpringConfig {
        from: spec.initial_scale,
        to: 1.0,
        start_frame: spec.start_frame,
        stiffness: spec.stiffness,
        damping: spec.damping,
        mass: 1.0,
        initial_velocity: -2.0,
    };
    let scale = eval_spring(&spring_cfg, frame, fps).max(0.15);

    let (loaded, glyphs, text_w, cap_h) = fonts.shape_single_line_origin(
        &spec.text,
        &spec.font_family,
        spec.font_weight,
        false,
        spec.font_size,
        spec.letter_spacing,
    )?;

    let intrinsic_w = text_w + spec.pad_x * 2.0 + spec.border_width * 2.0;
    let intrinsic_h =
        (cap_h * 1.48).max(spec.font_size * 1.15) + spec.pad_y * 2.0 + spec.border_width * 2.0;

    let box_w = if rect.width() > 0.5 {
        rect.width()
    } else {
        intrinsic_w
    };
    let box_h = if rect.height() > 0.5 {
        rect.height()
    } else {
        intrinsic_h
    };
    let cx = if rect.width() > 0.5 {
        (rect.x0 + rect.x1) * 0.5
    } else {
        rect.x0 + box_w * 0.5
    };
    let cy = if rect.height() > 0.5 {
        (rect.y0 + rect.y1) * 0.5
    } else {
        rect.y0 + box_h * 0.5
    };

    let stamp_rect = Rect::new(
        cx - box_w * 0.5,
        cy - box_h * 0.5,
        cx + box_w * 0.5,
        cy + box_h * 0.5,
    );
    let radius = spec.border_radius.clamp(0.0, box_w.min(box_h) * 0.45);
    let outer_rr = RoundedRect::from_rect(stamp_rect, radius);

    // Rotate & scale cleanly around stamp box center via kurbo::Affine
    let stamp_xform = xform
        * Affine::translate((cx, cy))
        * Affine::rotate(spec.rotate_deg.to_radians())
        * Affine::scale(scale)
        * Affine::translate((-cx, -cy));

    let ink_rgba = eval_color_rgba(&spec.color, frame);
    let ink_col = ink_rgba.with_alpha_mul(slam_alpha).to_peniko();

    // Dynamic impact shadow that tightens as the stamp lands from scale 1.85 -> 1.0
    let hover = (scale - 1.0).max(0.0);
    let shadow_dy = 4.0 + hover * 18.0;
    let shadow_blur = (7.0 + hover * 16.0).max(1.0);
    let shadow_alpha = (0.20 * slam_alpha * (1.0 - (hover as f32 * 0.45)).clamp(0.2, 1.0)).max(0.0);
    if shadow_alpha > 0.01 {
        let sh_rect = Rect::new(
            stamp_rect.x0,
            stamp_rect.y0 + shadow_dy,
            stamp_rect.x1,
            stamp_rect.y1 + shadow_dy,
        );
        scene.draw_blurred_rounded_rect(
            stamp_xform,
            sh_rect,
            Color::new([0.04, 0.06, 0.10, shadow_alpha]),
            radius,
            shadow_blur,
        );
    }

    // Background fill (explicit bg_color or subtle 9% ink tint for legibility over grids)
    if let Some(bg_track) = &spec.bg_color {
        let bg_col = eval_color(bg_track, frame, slam_alpha);
        if bg_col.components[3] > 1e-4 {
            scene.fill(Fill::NonZero, stamp_xform, bg_col, None, &outer_rr);
        }
    } else {
        let tint = ink_rgba.with_alpha_mul(0.09 * slam_alpha).to_peniko();
        scene.fill(Fill::NonZero, stamp_xform, tint, None, &outer_rr);
    }

    // Outer heavy rubber-stamp border
    let bw = spec.border_width.max(1.0);
    scene.stroke(
        &Stroke::new(bw).with_join(Join::Round),
        stamp_xform,
        ink_col,
        None,
        &outer_rr,
    );

    // Inner double-line archival stamp border
    let inset = bw + 3.2;
    if box_w > inset * 2.0 + 8.0 && box_h > inset * 2.0 + 8.0 {
        let inner_rect = Rect::new(
            stamp_rect.x0 + inset,
            stamp_rect.y0 + inset,
            stamp_rect.x1 - inset,
            stamp_rect.y1 - inset,
        );
        let inner_rr = RoundedRect::from_rect(inner_rect, (radius - 2.5).max(1.0));
        let inner_col = ink_rgba.with_alpha_mul(0.62 * slam_alpha).to_peniko();
        scene.stroke(
            &Stroke::new((bw * 0.34).max(1.2)),
            stamp_xform,
            inner_col,
            None,
            &inner_rr,
        );
    }

    // Optically centered stamp typography
    let tx = cx - text_w * 0.5;
    let ty = cy + cap_h * 0.5;
    scene
        .draw_glyphs(&loaded.data)
        .font_size(spec.font_size as f32)
        .transform(stamp_xform * Affine::translate((tx, ty)))
        .brush(ink_col)
        .hint(false)
        .draw(Fill::NonZero, glyphs.into_iter());

    Ok(())
}

// ===========================================================================
// 3. Cryptographic Digest BitMatrix (`BitMatrixSpec`, `draw_bit_matrix`)
// ===========================================================================

/// An `M × N` cryptographic digest bit matrix (e.g. `16 × 16 = 256` SHA-256 bits)
/// comparing `hex_a` vs `hex_b` with a diagonal avalanche flip wave, glowing
/// coral/mint flipped tiles, and live flipped-bit readout.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BitMatrixSpec {
    pub hex_a: String,
    pub hex_b: String,
    #[serde(default = "default_matrix_rows")]
    pub rows: usize,
    #[serde(default = "default_matrix_cols")]
    pub cols: usize,
    #[serde(default = "default_zero")]
    pub flip_progress: AnimValue,
    #[serde(default = "default_matrix_gap")]
    pub cell_gap: f64,
    #[serde(default = "default_matrix_radius")]
    pub border_radius: f64,
    #[serde(default = "default_bit_zero_color")]
    pub zero_color: ColorTrack,
    #[serde(default = "default_bit_one_color")]
    pub one_color: ColorTrack,
    #[serde(default = "default_bit_flip_to_one_color")]
    pub flip_to_one_color: ColorTrack,
    #[serde(default = "default_bit_flip_to_zero_color")]
    pub flip_to_zero_color: ColorTrack,
    #[serde(default = "default_bit_text_color")]
    pub text_color: ColorTrack,
    #[serde(default = "default_bit_readout_color")]
    pub readout_color: ColorTrack,
    #[serde(default = "default_mono_family")]
    pub font_family: String,
    #[serde(default = "default_true")]
    pub show_bits: bool,
    #[serde(default = "default_true")]
    pub show_readout: bool,
    #[serde(default = "default_true")]
    pub show_hex_headers: bool,
    #[serde(default)]
    pub label_a: Option<String>,
    #[serde(default)]
    pub label_b: Option<String>,
    #[serde(default = "default_true")]
    pub glow: bool,
}

/// Decode a hexadecimal digest string into MSB-first bit values (`0` or `1`),
/// padded with zeroes or truncated to `total_bits`.
pub fn hex_to_bits(hex: &str, total_bits: usize) -> Vec<u8> {
    let trimmed = hex
        .trim()
        .strip_prefix("0x")
        .or_else(|| hex.trim().strip_prefix("0X"))
        .unwrap_or(hex.trim());
    let mut bits = Vec::with_capacity(total_bits);
    for b in trimmed.bytes() {
        let nibble = match b {
            b'0'..=b'9' => b - b'0',
            b'a'..=b'f' => b - b'a' + 10,
            b'A'..=b'F' => b - b'A' + 10,
            _ => continue,
        };
        for shift in (0..4).rev() {
            if bits.len() >= total_bits {
                return bits;
            }
            bits.push((nibble >> shift) & 1);
        }
    }
    bits.resize(total_bits, 0);
    bits
}

/// Compute exact Hamming distance (number of differing bits) between `hex_a` and `hex_b`.
pub fn count_flipped_bits(hex_a: &str, hex_b: &str, total_bits: usize) -> usize {
    let a = hex_to_bits(hex_a, total_bits);
    let b = hex_to_bits(hex_b, total_bits);
    a.iter().zip(b.iter()).filter(|(x, y)| x != y).count()
}

fn abbreviate_hex(hex: &str) -> String {
    let clean: String = hex
        .trim()
        .strip_prefix("0x")
        .or_else(|| hex.trim().strip_prefix("0X"))
        .unwrap_or(hex.trim())
        .chars()
        .filter(|c| c.is_ascii_hexdigit())
        .collect();
    if clean.len() <= 20 {
        clean
    } else {
        format!("{}...{}", &clean[..10], &clean[clean.len() - 6..])
    }
}

/// Draw an `M × N` cryptographic digest bit comparison matrix with animated flip wave.
pub fn draw_bit_matrix(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    rect: Rect,
    spec: &BitMatrixSpec,
    frame: f64,
    fps: f64,
) -> Result<()> {
    draw_bit_matrix_with_xform(scene, fonts, Affine::IDENTITY, rect, spec, frame, fps, 1.0)
}

/// Transform- and opacity-aware variant of [`draw_bit_matrix`].
#[allow(clippy::too_many_arguments)]
pub fn draw_bit_matrix_with_xform(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    rect: Rect,
    spec: &BitMatrixSpec,
    frame: f64,
    fps: f64,
    alpha: f32,
) -> Result<()> {
    if alpha <= 1e-4 || rect.width() <= 1.0 || rect.height() <= 1.0 {
        return Ok(());
    }

    let rows = spec.rows.max(1);
    let cols = spec.cols.max(1);
    let total_bits = rows * cols;
    let bits_a = hex_to_bits(&spec.hex_a, total_bits);
    let bits_b = hex_to_bits(&spec.hex_b, total_bits);

    let flip_p = eval_anim(&spec.flip_progress, frame, fps).clamp(0.0, 1.0);

    let header_h = if spec.show_hex_headers && rect.height() >= 180.0 {
        36.0
    } else {
        0.0
    };
    let readout_h = if spec.show_readout && rect.height() >= 140.0 {
        50.0
    } else {
        0.0
    };

    let inner_x0 = rect.x0 + 8.0;
    let inner_x1 = rect.x1 - 8.0;
    let inner_y0 = rect.y0 + header_h + 6.0;
    let inner_y1 = rect.y1 - readout_h - 6.0;
    let avail_w = (inner_x1 - inner_x0).max(16.0);
    let avail_h = (inner_y1 - inner_y0).max(16.0);

    let gap = spec.cell_gap.max(0.0);
    let max_cell_w = ((avail_w - gap * (cols.saturating_sub(1) as f64)) / cols as f64).max(3.0);
    let max_cell_h = ((avail_h - gap * (rows.saturating_sub(1) as f64)) / rows as f64).max(3.0);
    let cell_size = max_cell_w.min(max_cell_h);

    let grid_w = cell_size * cols as f64 + gap * (cols.saturating_sub(1) as f64);
    let grid_h = cell_size * rows as f64 + gap * (rows.saturating_sub(1) as f64);
    let grid_x0 = inner_x0 + (avail_w - grid_w) * 0.5;
    let grid_y0 = inner_y0 + (avail_h - grid_h) * 0.5;

    let zero_rgba = eval_color_rgba(&spec.zero_color, frame);
    let one_rgba = eval_color_rgba(&spec.one_color, frame);
    let flip_one_rgba = eval_color_rgba(&spec.flip_to_one_color, frame);
    let flip_zero_rgba = eval_color_rgba(&spec.flip_to_zero_color, frame);
    let text_rgba = eval_color_rgba(&spec.text_color, frame);
    let radius = spec.border_radius.clamp(0.0, cell_size * 0.38);

    // Optional compact digest comparison header above the matrix
    if header_h > 0.0 {
        let header_font_size = (rect.width() * 0.022).clamp(11.0, 14.5);
        let la = spec.label_a.as_deref().unwrap_or("A");
        let lb = spec.label_b.as_deref().unwrap_or("B");
        let hdr_text = format!(
            "{la}: {}   ->   {lb}: {}",
            abbreviate_hex(&spec.hex_a),
            abbreviate_hex(&spec.hex_b)
        );
        let (hfont, hglyphs, hw, hcap) = fonts.shape_single_line_origin(
            &hdr_text,
            &spec.font_family,
            FontWeight::Semibold,
            false,
            header_font_size,
            0.3,
        )?;
        let hx = (rect.x0 + rect.x1 - hw) * 0.5;
        let hy = rect.y0 + (header_h + hcap) * 0.5;
        let hdr_col = text_rgba.with_alpha_mul(0.82 * alpha).to_peniko();
        scene
            .draw_glyphs(&hfont.data)
            .font_size(header_font_size as f32)
            .transform(xform * Affine::translate((hx, hy)))
            .brush(hdr_col)
            .hint(false)
            .draw(Fill::NonZero, hglyphs.into_iter());
    }

    // Pre-shape "0" and "1" once for all M×N cells
    let bit_font_size = (cell_size * 0.56).clamp(9.0, 22.0);
    let pre_shaped_bits = if spec.show_bits && cell_size >= 13.0 {
        let (f0, g0, w0, c0) = fonts.shape_single_line_origin(
            "0",
            &spec.font_family,
            FontWeight::Bold,
            false,
            bit_font_size,
            0.0,
        )?;
        let (f1, g1, w1, c1) = fonts.shape_single_line_origin(
            "1",
            &spec.font_family,
            FontWeight::Bold,
            false,
            bit_font_size,
            0.0,
        )?;
        Some((f0, g0, w0, c0, f1, g1, w1, c1))
    } else {
        None
    };

    let row_denom = (rows.saturating_sub(1)).max(1) as f64;
    let col_denom = (cols.saturating_sub(1)).max(1) as f64;
    let wave_band = 0.16_f64;

    let mut flipped_so_far = 0usize;

    for r in 0..rows {
        for c in 0..cols {
            let idx = r * cols + c;
            let ba = bits_a[idx];
            let bb = bits_b[idx];
            let is_flipped = ba != bb;

            let diag = (r as f64 / row_denom) * 0.55 + (c as f64 / col_denom) * 0.45;
            let cell_t = if flip_p <= 0.0 {
                0.0
            } else if flip_p >= 1.0 {
                1.0
            } else {
                let head = flip_p * (1.0 + wave_band);
                ((head - diag) / wave_band).clamp(0.0, 1.0)
            };
            let s = cell_t * cell_t * (3.0 - 2.0 * cell_t);

            let cx0 = grid_x0 + c as f64 * (cell_size + gap);
            let cy0 = grid_y0 + r as f64 * (cell_size + gap);
            let cell_rect = Rect::new(cx0, cy0, cx0 + cell_size, cy0 + cell_size);
            let center_x = cx0 + cell_size * 0.5;
            let center_y = cy0 + cell_size * 0.5;

            let base_rgba = if ba == 1 { one_rgba } else { zero_rgba };

            let (active_bit, fill_rgba, border_rgba, glow_strength, scale_x) = if is_flipped {
                let target_rgba = if bb == 1 {
                    flip_one_rgba
                } else {
                    flip_zero_rgba
                };
                if s >= 0.5 {
                    flipped_so_far += 1;
                }
                let flip_scale = (1.0 - 2.0 * s).abs().max(0.10);
                let pulse = (1.0 - (s - 0.5).abs() * 2.0).clamp(0.0, 1.0);
                let fill = if s < 0.5 {
                    base_rgba.lerp(target_rgba, (s * 0.8) as f32)
                } else {
                    let settled = target_rgba.with_alpha_mul(0.88);
                    settled.lerp(
                        RgbaF32 {
                            r: 1.0,
                            g: 1.0,
                            b: 1.0,
                            a: 1.0,
                        },
                        (pulse * 0.35) as f32,
                    )
                };
                let border = if s >= 0.5 {
                    target_rgba.lerp(
                        RgbaF32 {
                            r: 1.0,
                            g: 1.0,
                            b: 1.0,
                            a: 1.0,
                        },
                        0.32,
                    )
                } else {
                    RgbaF32 {
                        r: 0.32,
                        g: 0.45,
                        b: 0.64,
                        a: 0.45,
                    }
                };
                let shown_bit = if s >= 0.5 { bb } else { ba };
                let gstr = if s >= 0.5 {
                    (0.45 + 0.55 * pulse) * ((s - 0.4) / 0.6).clamp(0.0, 1.0)
                } else {
                    0.0
                };
                (shown_bit, fill, border, gstr, flip_scale)
            } else {
                // Dim unchanged tiles gently as the wave passes so flipped tiles pop
                let dim = 1.0 - 0.22 * (s as f32);
                let fill = RgbaF32 {
                    r: base_rgba.r * dim,
                    g: base_rgba.g * dim,
                    b: base_rgba.b * dim,
                    a: base_rgba.a,
                };
                let border = RgbaF32 {
                    r: 0.24,
                    g: 0.36,
                    b: 0.54,
                    a: 0.40 * dim,
                };
                (ba, fill, border, 0.0, 1.0)
            };

            let tile_xform = if (scale_x - 1.0).abs() > 1e-3 {
                xform
                    * Affine::translate((center_x, center_y))
                    * Affine::scale_non_uniform(scale_x, 1.0)
                    * Affine::translate((-center_x, -center_y))
            } else {
                xform
            };

            // Glow halo behind flipped coral/mint tiles
            if spec.glow && glow_strength > 0.02 {
                let glow_col = border_rgba
                    .with_alpha_mul((0.46 * glow_strength as f32) * alpha)
                    .to_peniko();
                scene.draw_blurred_rounded_rect(
                    tile_xform,
                    cell_rect.inflate(1.5, 1.5),
                    glow_col,
                    radius + 1.5,
                    (cell_size * 0.24).clamp(2.5, 7.5),
                );
            }

            let tile_rr = RoundedRect::from_rect(cell_rect, radius);
            scene.fill(
                Fill::NonZero,
                tile_xform,
                fill_rgba.with_alpha_mul(alpha).to_peniko(),
                None,
                &tile_rr,
            );
            scene.stroke(
                &Stroke::new(if is_flipped && s >= 0.5 { 1.4 } else { 0.9 }),
                tile_xform,
                border_rgba.with_alpha_mul(alpha).to_peniko(),
                None,
                &tile_rr,
            );

            if let Some((f0, g0, w0, c0, f1, g1, w1, c1)) = &pre_shaped_bits
                && scale_x > 0.22
            {
                let (font, glyphs, gw, gcap) = if active_bit == 1 {
                    (f1, g1, *w1, *c1)
                } else {
                    (f0, g0, *w0, *c0)
                };
                let glyph_col = if is_flipped && s >= 0.5 {
                    Color::new([0.04, 0.08, 0.14, 0.96 * alpha])
                } else {
                    let mut op = if active_bit == 1 { 0.85 } else { 0.45 };
                    if !is_flipped {
                        op *= 1.0 - 0.25 * (s as f32);
                    }
                    text_rgba.with_alpha_mul(op * alpha).to_peniko()
                };
                let tx = center_x - gw * 0.5;
                let ty = center_y + gcap * 0.5;
                scene
                    .draw_glyphs(&font.data)
                    .font_size(bit_font_size as f32)
                    .transform(tile_xform * Affine::translate((tx, ty)))
                    .brush(glyph_col)
                    .hint(false)
                    .draw(Fill::NonZero, glyphs.iter().copied());
            }
        }
    }

    // Live flip count readout pill (`131 / 256 BITS FLIPPED · 51.2%`)
    if readout_h > 0.0 {
        let pct = (flipped_so_far as f64 / total_bits.max(1) as f64) * 100.0;
        let readout = format!("{flipped_so_far} / {total_bits} BITS FLIPPED · {pct:.1}%");
        let ro_font_size = (rect.width() * 0.028).clamp(13.0, 19.0);
        let (rfont, rglyphs, rw, rcap) = fonts.shape_single_line_origin(
            &readout,
            &spec.font_family,
            FontWeight::Bold,
            false,
            ro_font_size,
            0.8,
        )?;

        let pill_w = (rw + 40.0).min(rect.width() - 16.0).max(rw + 16.0);
        let pill_h = (ro_font_size * 1.95).min(readout_h - 6.0);
        let pill_x0 = (rect.x0 + rect.x1 - pill_w) * 0.5;
        let pill_y0 = rect.y1 - readout_h + (readout_h - pill_h) * 0.5;
        let pill_rect = Rect::new(pill_x0, pill_y0, pill_x0 + pill_w, pill_y0 + pill_h);
        let pill_rr = RoundedRect::from_rect(pill_rect, pill_h * 0.5);

        scene.fill(
            Fill::NonZero,
            xform,
            Color::new([0.05, 0.09, 0.16, 0.92 * alpha]),
            None,
            &pill_rr,
        );
        let border_c = if flipped_so_far > 0 {
            flip_one_rgba.with_alpha_mul(0.80 * alpha).to_peniko()
        } else {
            Color::new([0.24, 0.35, 0.52, 0.70 * alpha])
        };
        scene.stroke(&Stroke::new(1.5), xform, border_c, None, &pill_rr);

        let rcol = eval_color(&spec.readout_color, frame, alpha);
        let rx = pill_x0 + (pill_w - rw) * 0.5;
        let ry = pill_y0 + (pill_h + rcap) * 0.5;
        scene
            .draw_glyphs(&rfont.data)
            .font_size(ro_font_size as f32)
            .transform(xform * Affine::translate((rx, ry)))
            .brush(rcol)
            .hint(false)
            .draw(Fill::NonZero, rglyphs.into_iter());
    }

    Ok(())
}

// ===========================================================================
// 4. Publication-Grade 2D Log-Log Plot (`LogCurve`, `LogPlotSpec`, `draw_log_plot`)
// ===========================================================================

/// Callout pill anchored to a `(x, y)` data point on a [`LogPlotSpec`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LogCallout {
    pub x: f64,
    pub y: f64,
    pub label: String,
    #[serde(default)]
    pub color: Option<ColorTrack>,
    #[serde(default)]
    pub offset: [f64; 2],
    #[serde(default)]
    pub reveal_at: Option<f64>,
}

/// A plotted curve on a 2D log-log chart.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LogCurve {
    pub label: String,
    pub color: ColorTrack,
    pub points: Vec<(f64, f64)>,
    #[serde(default = "default_curve_stroke_width")]
    pub stroke_width: f64,
    #[serde(default)]
    pub dashed: bool,
    #[serde(default = "default_true")]
    pub show_markers: bool,
    #[serde(default)]
    pub area_fill_alpha: f32,
    #[serde(default)]
    pub callouts: Vec<LogCallout>,
}

/// Publication-grade 2D log-log chart specification with typographic `10^k` ticks,
/// logarithmic minor/major gridlines, reveal-clipped curves, active beacons, and callout pills.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LogPlotSpec {
    #[serde(default = "default_x_min_exp")]
    pub x_min_exp: i32,
    #[serde(default = "default_x_max_exp")]
    pub x_max_exp: i32,
    #[serde(default = "default_y_min_exp")]
    pub y_min_exp: i32,
    #[serde(default = "default_y_max_exp")]
    pub y_max_exp: i32,
    pub curves: Vec<LogCurve>,
    #[serde(default = "default_one")]
    pub reveal_progress: AnimValue,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub x_label: Option<String>,
    #[serde(default)]
    pub y_label: Option<String>,
    #[serde(default)]
    pub callouts: Vec<LogCallout>,
    #[serde(default)]
    pub crossover_x: Option<f64>,
    #[serde(default)]
    pub crossover_label: Option<String>,
    #[serde(default)]
    pub points_are_log10: bool,
    #[serde(default = "default_plot_bg")]
    pub bg_color: Option<ColorTrack>,
    #[serde(default = "default_plot_grid_color")]
    pub grid_color: ColorTrack,
    #[serde(default = "default_plot_minor_grid_color")]
    pub minor_grid_color: ColorTrack,
    #[serde(default = "default_plot_axis_color")]
    pub axis_color: ColorTrack,
    #[serde(default = "default_plot_text_color")]
    pub text_color: ColorTrack,
    #[serde(default = "default_mono_family")]
    pub font_family: String,
    #[serde(default = "default_true")]
    pub show_minor_grid: bool,
    #[serde(default = "default_true")]
    pub show_legend: bool,
    #[serde(default = "default_plot_radius")]
    pub border_radius: f64,
}

#[allow(clippy::too_many_arguments)]
fn draw_power_of_ten_label(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    anchor_x: f64,
    baseline_y: f64,
    exp: i32,
    font_family: &str,
    font_size: f64,
    color: Color,
    align: TextAlign,
) -> Result<()> {
    let exp_size = (font_size * 0.70).max(8.0);
    let (base_font, base_glyphs, base_w, base_cap) = fonts.shape_single_line_origin(
        "10",
        font_family,
        FontWeight::Semibold,
        false,
        font_size,
        0.0,
    )?;
    let exp_str = exp.to_string();
    let (exp_font, exp_glyphs, exp_w, _) = fonts.shape_single_line_origin(
        &exp_str,
        font_family,
        FontWeight::Bold,
        false,
        exp_size,
        0.0,
    )?;

    let total_w = base_w + 1.0 + exp_w;
    let start_x = match align {
        TextAlign::Left => anchor_x,
        TextAlign::Center => anchor_x - total_w * 0.5,
        TextAlign::Right => anchor_x - total_w,
    };

    scene
        .draw_glyphs(&base_font.data)
        .font_size(font_size as f32)
        .transform(xform * Affine::translate((start_x, baseline_y)))
        .brush(color)
        .hint(false)
        .draw(Fill::NonZero, base_glyphs.into_iter());

    let exp_x = start_x + base_w + 1.0;
    let exp_y = baseline_y - base_cap * 0.54;
    scene
        .draw_glyphs(&exp_font.data)
        .font_size(exp_size as f32)
        .transform(xform * Affine::translate((exp_x, exp_y)))
        .brush(color)
        .hint(false)
        .draw(Fill::NonZero, exp_glyphs.into_iter());

    Ok(())
}

/// Draw a publication-grade 2D log-log plot with animated curve reveal and callout pills.
pub fn draw_log_plot(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    rect: Rect,
    spec: &LogPlotSpec,
    frame: f64,
    fps: f64,
) -> Result<()> {
    draw_log_plot_with_xform(scene, fonts, Affine::IDENTITY, rect, spec, frame, fps, 1.0)
}

/// Transform- and opacity-aware variant of [`draw_log_plot`].
#[allow(clippy::too_many_arguments)]
pub fn draw_log_plot_with_xform(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    rect: Rect,
    spec: &LogPlotSpec,
    frame: f64,
    fps: f64,
    alpha: f32,
) -> Result<()> {
    if alpha <= 1e-4 || rect.width() <= 2.0 || rect.height() <= 2.0 {
        return Ok(());
    }

    let x_min_e = spec.x_min_exp;
    let x_max_e = spec.x_max_exp.max(x_min_e + 1);
    let y_min_e = spec.y_min_exp;
    let y_max_e = spec.y_max_exp.max(y_min_e + 1);

    let x_span = (x_max_e - x_min_e) as f64;
    let y_span = (y_max_e - y_min_e) as f64;

    // 1. Card backdrop & frame border
    let radius = spec
        .border_radius
        .clamp(0.0, rect.width().min(rect.height()) * 0.25);
    let outer_rr = RoundedRect::from_rect(rect, radius);
    if let Some(bg) = &spec.bg_color {
        let bg_col = eval_color(bg, frame, alpha);
        if bg_col.components[3] > 1e-4 {
            scene.fill(Fill::NonZero, xform, bg_col, None, &outer_rr);
        }
    }
    let axis_rgba = eval_color_rgba(&spec.axis_color, frame);
    scene.stroke(
        &Stroke::new(1.2),
        xform,
        axis_rgba.with_alpha_mul(0.45 * alpha).to_peniko(),
        None,
        &outer_rr,
    );

    // 2. Plot area margins (clamped safely for small test rects)
    let pad_left = (if spec.y_label.is_some() { 82.0_f64 } else { 64.0_f64 }).min(rect.width() * 0.25);
    let pad_right = 28.0_f64.min(rect.width() * 0.12);
    let pad_top = (if spec.title.is_some() { 54.0_f64 } else { 26.0_f64 }).min(rect.height() * 0.24);
    let pad_bottom = (if spec.x_label.is_some() { 64.0_f64 } else { 44.0_f64 }).min(rect.height() * 0.26);

    let plot_rect = Rect::new(
        rect.x0 + pad_left,
        rect.y0 + pad_top,
        (rect.x1 - pad_right).max(rect.x0 + pad_left + 10.0),
        (rect.y1 - pad_bottom).max(rect.y0 + pad_top + 10.0),
    );

    let to_log_x = |x: f64| -> f64 {
        if spec.points_are_log10 {
            x
        } else {
            x.max(1e-300).log10()
        }
    };
    let to_log_y = |y: f64| -> f64 {
        if spec.points_are_log10 {
            y
        } else {
            y.max(1e-300).log10()
        }
    };
    let map_log_pt = |lx: f64, ly: f64| -> Point {
        let u = (lx - x_min_e as f64) / x_span;
        let v = (ly - y_min_e as f64) / y_span;
        Point::new(
            plot_rect.x0 + u * plot_rect.width(),
            plot_rect.y1 - v * plot_rect.height(),
        )
    };
    let map_data_pt = |x: f64, y: f64| -> Point { map_log_pt(to_log_x(x), to_log_y(y)) };

    // 3. Logarithmic minor & major gridlines
    let mut minor_grid = BezPath::new();
    let mut major_grid = BezPath::new();

    for e in x_min_e..=x_max_e {
        let x_px = map_log_pt(e as f64, y_min_e as f64).x;
        major_grid.move_to((x_px, plot_rect.y0));
        major_grid.line_to((x_px, plot_rect.y1));

        if spec.show_minor_grid && e < x_max_e {
            for m in 2..=9 {
                let lx = e as f64 + (m as f64).log10();
                let mx = map_log_pt(lx, y_min_e as f64).x;
                minor_grid.move_to((mx, plot_rect.y0));
                minor_grid.line_to((mx, plot_rect.y1));
            }
        }
    }

    for e in y_min_e..=y_max_e {
        let y_px = map_log_pt(x_min_e as f64, e as f64).y;
        major_grid.move_to((plot_rect.x0, y_px));
        major_grid.line_to((plot_rect.x1, y_px));

        if spec.show_minor_grid && e < y_max_e {
            for m in 2..=9 {
                let ly = e as f64 + (m as f64).log10();
                let my = map_log_pt(x_min_e as f64, ly).y;
                minor_grid.move_to((plot_rect.x0, my));
                minor_grid.line_to((plot_rect.x1, my));
            }
        }
    }

    if spec.show_minor_grid {
        let c_minor = eval_color(&spec.minor_grid_color, frame, alpha);
        scene.stroke(&Stroke::new(0.75), xform, c_minor, None, &minor_grid);
    }
    let c_major = eval_color(&spec.grid_color, frame, alpha);
    scene.stroke(&Stroke::new(1.0), xform, c_major, None, &major_grid);

    // 4. Axes & crisp typographic 10^k ticks
    let mut axes = BezPath::new();
    axes.move_to((plot_rect.x0, plot_rect.y0));
    axes.line_to((plot_rect.x0, plot_rect.y1));
    axes.line_to((plot_rect.x1, plot_rect.y1));

    let tick_len = 5.5;
    for e in x_min_e..=x_max_e {
        let x_px = map_log_pt(e as f64, y_min_e as f64).x;
        axes.move_to((x_px, plot_rect.y1));
        axes.line_to((x_px, plot_rect.y1 + tick_len));
    }
    for e in y_min_e..=y_max_e {
        let y_px = map_log_pt(x_min_e as f64, e as f64).y;
        axes.move_to((plot_rect.x0 - tick_len, y_px));
        axes.line_to((plot_rect.x0, y_px));
    }
    let c_axis = axis_rgba.with_alpha_mul(alpha).to_peniko();
    scene.stroke(
        &Stroke::new(1.8).with_caps(Cap::Round),
        xform,
        c_axis,
        None,
        &axes,
    );

    let tick_col = eval_color(&spec.text_color, frame, 0.88 * alpha);
    let tick_size = (rect.width() * 0.019).clamp(10.5, 14.0);

    let x_decade_px = plot_rect.width() / x_span;
    let x_step = if x_decade_px >= 48.0 {
        1
    } else if x_decade_px >= 24.0 {
        2
    } else {
        3
    };
    for e in x_min_e..=x_max_e {
        if (e - x_min_e) % x_step != 0 && e != x_max_e {
            continue;
        }
        let x_px = map_log_pt(e as f64, y_min_e as f64).x;
        draw_power_of_ten_label(
            scene,
            fonts,
            xform,
            x_px,
            plot_rect.y1 + tick_len + tick_size + 5.0,
            e,
            &spec.font_family,
            tick_size,
            tick_col,
            TextAlign::Center,
        )?;
    }

    let y_decade_px = plot_rect.height() / y_span;
    let y_step = if y_decade_px >= 28.0 {
        1
    } else if y_decade_px >= 14.0 {
        2
    } else {
        3
    };
    for e in y_min_e..=y_max_e {
        if (e - y_min_e) % y_step != 0 && e != y_max_e {
            continue;
        }
        let y_px = map_log_pt(x_min_e as f64, e as f64).y;
        draw_power_of_ten_label(
            scene,
            fonts,
            xform,
            plot_rect.x0 - tick_len - 6.0,
            y_px + tick_size * 0.36,
            e,
            &spec.font_family,
            tick_size,
            tick_col,
            TextAlign::Right,
        )?;
    }

    // 5. Title & axis labels
    let text_col = eval_color(&spec.text_color, frame, alpha);
    if let Some(title) = &spec.title {
        let t_size = (rect.width() * 0.024).clamp(13.0, 18.0);
        let (tf, tg, _, tcap) = fonts.shape_single_line_origin(
            title,
            &spec.font_family,
            FontWeight::Bold,
            false,
            t_size,
            0.5,
        )?;
        let tx = plot_rect.x0;
        let ty = rect.y0 + (pad_top + tcap) * 0.5;
        scene
            .draw_glyphs(&tf.data)
            .font_size(t_size as f32)
            .transform(xform * Affine::translate((tx, ty)))
            .brush(text_col)
            .hint(false)
            .draw(Fill::NonZero, tg.into_iter());
    }

    if let Some(xl) = &spec.x_label {
        let l_size = (rect.width() * 0.018).clamp(11.0, 14.0);
        let (lf, lg, lw, _) = fonts.shape_single_line_origin(
            xl,
            &spec.font_family,
            FontWeight::Medium,
            false,
            l_size,
            0.6,
        )?;
        let lx = (plot_rect.x0 + plot_rect.x1 - lw) * 0.5;
        let ly = rect.y1 - 12.0;
        scene
            .draw_glyphs(&lf.data)
            .font_size(l_size as f32)
            .transform(xform * Affine::translate((lx, ly)))
            .brush(eval_color(&spec.text_color, frame, 0.78 * alpha))
            .hint(false)
            .draw(Fill::NonZero, lg.into_iter());
    }

    if let Some(yl) = &spec.y_label {
        let l_size = (rect.width() * 0.018).clamp(11.0, 14.0);
        let (lf, lg, lw, lcap) = fonts.shape_single_line_origin(
            yl,
            &spec.font_family,
            FontWeight::Medium,
            false,
            l_size,
            0.6,
        )?;
        let anchor_x = rect.x0 + 18.0 + lcap * 0.5;
        let anchor_y = (plot_rect.y0 + plot_rect.y1) * 0.5;
        let rot_xform = xform
            * Affine::translate((anchor_x, anchor_y))
            * Affine::rotate(-FRAC_PI_2)
            * Affine::translate((-lw * 0.5, 0.0));
        scene
            .draw_glyphs(&lf.data)
            .font_size(l_size as f32)
            .transform(rot_xform)
            .brush(eval_color(&spec.text_color, frame, 0.78 * alpha))
            .hint(false)
            .draw(Fill::NonZero, lg.into_iter());
    }

    // 6. Optional vertical crossover reference line
    let reveal = eval_anim(&spec.reveal_progress, frame, fps).clamp(0.0, 1.0);
    if let Some(cx_val) = spec.crossover_x {
        let lx = to_log_x(cx_val);
        let u = (lx - x_min_e as f64) / x_span;
        if (0.0..=1.0).contains(&u) && reveal >= u {
            let cx_px = plot_rect.x0 + u * plot_rect.width();
            let fade = ((reveal - u) / 0.08).clamp(0.0, 1.0) as f32 * alpha;
            let mut dash = BezPath::new();
            dash.move_to((cx_px, plot_rect.y0 + 4.0));
            dash.line_to((cx_px, plot_rect.y1));
            let amber = Color::new([0.98, 0.75, 0.14, 0.85 * fade]);
            scene.stroke(
                &Stroke::new(1.8).with_dashes(0.0, &[6.0, 5.0]),
                xform,
                amber,
                None,
                &dash,
            );
            if let Some(label) = &spec.crossover_label {
                let b_size = 11.5;
                let (bf, bg, bw, bcap) = fonts.shape_single_line_origin(
                    label,
                    &spec.font_family,
                    FontWeight::Bold,
                    false,
                    b_size,
                    0.5,
                )?;
                let pw = bw + 16.0;
                let ph = 22.0;
                let px = (cx_px - pw * 0.5).clamp(plot_rect.x0 + 4.0, plot_rect.x1 - pw - 4.0);
                let py = if spec.show_legend && !spec.curves.is_empty() {
                    plot_rect.y0 + 46.0
                } else {
                    plot_rect.y0 + 6.0
                };
                let prr = RoundedRect::from_rect(Rect::new(px, py, px + pw, py + ph), 6.0);
                scene.fill(
                    Fill::NonZero,
                    xform,
                    Color::new([0.22, 0.15, 0.03, 0.92 * fade]),
                    None,
                    &prr,
                );
                scene.stroke(&Stroke::new(1.2), xform, amber, None, &prr);
                scene
                    .draw_glyphs(&bf.data)
                    .font_size(b_size as f32)
                    .transform(xform * Affine::translate((px + 8.0, py + (ph + bcap) * 0.5)))
                    .brush(Color::new([0.99, 0.92, 0.54, fade]))
                    .hint(false)
                    .draw(Fill::NonZero, bg.into_iter());
            }
        }
    }

    // 7. Animated curves under horizontal reveal clip
    let reveal_x = plot_rect.x0 + plot_rect.width() * reveal;
    let mut curve_mapped: Vec<Vec<Point>> = Vec::with_capacity(spec.curves.len());
    for curve in &spec.curves {
        let mut pts: Vec<Point> = curve
            .points
            .iter()
            .filter(|(x, y)| {
                x.is_finite()
                    && y.is_finite()
                    && (spec.points_are_log10 || (*x > 0.0 && *y > 0.0))
            })
            .map(|&(x, y)| map_data_pt(x, y))
            .collect();
        pts.sort_by(|a, b| a.x.total_cmp(&b.x));
        curve_mapped.push(pts);
    }

    if reveal > 1e-4 {
        let clip_rect = Rect::new(
            plot_rect.x0 - 4.0,
            plot_rect.y0 - 8.0,
            reveal_x + 2.0,
            plot_rect.y1 + 8.0,
        );
        scene.push_clip_layer(Fill::NonZero, xform, &clip_rect);

        for (curve, pts) in spec.curves.iter().zip(curve_mapped.iter()) {
            if pts.is_empty() {
                continue;
            }
            let c_rgba = eval_color_rgba(&curve.color, frame);
            let c_col = c_rgba.with_alpha_mul(alpha).to_peniko();

            if pts.len() >= 2 {
                let mut line_path = BezPath::new();
                line_path.move_to(pts[0]);
                for &pt in &pts[1..] {
                    line_path.line_to(pt);
                }

                // Optional subtle translucent gradient fill under the curve
                if curve.area_fill_alpha > 1e-3 {
                    let mut area = line_path.clone();
                    area.line_to((pts.last().unwrap().x, plot_rect.y1));
                    area.line_to((pts[0].x, plot_rect.y1));
                    area.close_path();
                    let top_c = c_rgba
                        .with_alpha_mul(curve.area_fill_alpha * alpha)
                        .to_peniko();
                    let bot_c = c_rgba.with_alpha_mul(0.0).to_peniko();
                    let grad = Gradient::new_linear(
                        Point::new(plot_rect.x0, plot_rect.y0),
                        Point::new(plot_rect.x0, plot_rect.y1),
                    )
                    .with_stops([(0.0_f32, top_c), (1.0_f32, bot_c)].as_slice());
                    scene.fill(Fill::NonZero, xform, &grad, None, &area);
                }

                // Soft outer vector glow
                let glow_col = c_rgba.with_alpha_mul(0.22 * alpha).to_peniko();
                let mut glow_st = Stroke::new(curve.stroke_width * 2.5)
                    .with_caps(Cap::Round)
                    .with_join(Join::Round);
                let mut main_st = Stroke::new(curve.stroke_width)
                    .with_caps(Cap::Round)
                    .with_join(Join::Round);
                if curve.dashed {
                    glow_st = glow_st.with_dashes(0.0, &[10.0, 7.0]);
                    main_st = main_st.with_dashes(0.0, &[10.0, 7.0]);
                }
                scene.stroke(&glow_st, xform, glow_col, None, &line_path);
                scene.stroke(&main_st, xform, c_col, None, &line_path);
            }

            if curve.show_markers {
                let r = (curve.stroke_width * 1.25).clamp(3.0, 6.0);
                for &pt in pts {
                    scene.fill(
                        Fill::NonZero,
                        xform,
                        Color::new([0.05, 0.09, 0.17, alpha]),
                        None,
                        &Circle::new(pt, r),
                    );
                    scene.stroke(&Stroke::new(2.0), xform, c_col, None, &Circle::new(pt, r));
                }
            }
        }

        scene.pop_layer();
    }

    // 8. Active leading marker beacons at the reveal wave tip
    if reveal > 0.01 && reveal < 0.999 {
        for (curve, pts) in spec.curves.iter().zip(curve_mapped.iter()) {
            if let Some(tip) = sample_polyline_at_x(pts, reveal_x) {
                let c_rgba = eval_color_rgba(&curve.color, frame);
                let halo = c_rgba.with_alpha_mul(0.32 * alpha).to_peniko();
                let core = c_rgba.with_alpha_mul(alpha).to_peniko();
                scene.fill(Fill::NonZero, xform, halo, None, &Circle::new(tip, 10.0));
                scene.fill(Fill::NonZero, xform, core, None, &Circle::new(tip, 4.8));
                scene.fill(
                    Fill::NonZero,
                    xform,
                    Color::new([1.0, 1.0, 1.0, 0.95 * alpha]),
                    None,
                    &Circle::new(tip, 2.2),
                );
            }
        }
    }

    // 9. Callout pills at active marker points (top-level + per-curve)
    let mut all_callouts: Vec<(&LogCallout, &ColorTrack)> = Vec::new();
    for c in &spec.callouts {
        let fallback = c.color.as_ref().unwrap_or(&spec.axis_color);
        all_callouts.push((c, fallback));
    }
    for curve in &spec.curves {
        for c in &curve.callouts {
            let col = c.color.as_ref().unwrap_or(&curve.color);
            all_callouts.push((c, col));
        }
    }

    for (callout, col_track) in all_callouts {
        let lx = to_log_x(callout.x);
        let ly = to_log_y(callout.y);
        let u_pt = ((lx - x_min_e as f64) / x_span).clamp(0.0, 1.0);
        let thresh = callout.reveal_at.unwrap_or(u_pt);
        let c_op = if reveal >= 0.999 && thresh <= 1.0 {
            1.0_f32
        } else {
            ((reveal - thresh) / 0.08).clamp(0.0, 1.0) as f32
        };
        let c_alpha = c_op * alpha;
        if c_alpha <= 0.02 {
            continue;
        }

        let pt = map_log_pt(lx, ly);
        let c_rgba = eval_color_rgba(col_track, frame);
        let c_col = c_rgba.with_alpha_mul(c_alpha).to_peniko();

        // Highlighted active marker dot
        scene.fill(
            Fill::NonZero,
            xform,
            c_rgba.with_alpha_mul(0.28 * c_alpha).to_peniko(),
            None,
            &Circle::new(pt, 9.5),
        );
        scene.fill(Fill::NonZero, xform, c_col, None, &Circle::new(pt, 4.5));

        // Measure callout pill
        let p_size = 12.0;
        let (pf, pg, pw_text, pcap) = fonts.shape_single_line_origin(
            &callout.label,
            &spec.font_family,
            FontWeight::Bold,
            false,
            p_size,
            0.3,
        )?;
        let pill_w = pw_text + 26.0;
        let pill_h = 26.0;
        let ox = if callout.offset[0].abs() < 1e-3 && callout.offset[1].abs() < 1e-3 {
            if u_pt > 0.65 { -pill_w * 0.5 - 16.0 } else { pill_w * 0.5 + 16.0 }
        } else {
            callout.offset[0]
        };
        let oy = if callout.offset[0].abs() < 1e-3 && callout.offset[1].abs() < 1e-3 {
            -26.0
        } else {
            callout.offset[1]
        };

        let mut pill_cx = pt.x + ox;
        let mut pill_cy = pt.y + oy;
        pill_cx = pill_cx.clamp(rect.x0 + pill_w * 0.5 + 8.0, rect.x1 - pill_w * 0.5 - 8.0);
        pill_cy = pill_cy.clamp(rect.y0 + pill_h * 0.5 + 8.0, rect.y1 - pill_h * 0.5 - 8.0);

        // Leader stem from marker to pill center
        let mut leader = BezPath::new();
        leader.move_to(pt);
        leader.line_to((pill_cx, pill_cy));
        scene.stroke(
            &Stroke::new(1.4),
            xform,
            c_rgba.with_alpha_mul(0.75 * c_alpha).to_peniko(),
            None,
            &leader,
        );

        let pill_rect = Rect::new(
            pill_cx - pill_w * 0.5,
            pill_cy - pill_h * 0.5,
            pill_cx + pill_w * 0.5,
            pill_cy + pill_h * 0.5,
        );
        let pill_rr = RoundedRect::from_rect(pill_rect, pill_h * 0.5);
        scene.fill(
            Fill::NonZero,
            xform,
            Color::new([0.05, 0.10, 0.19, 0.95 * c_alpha]),
            None,
            &pill_rr,
        );
        scene.stroke(&Stroke::new(1.4), xform, c_col, None, &pill_rr);

        // Small colored indicator dot inside pill
        scene.fill(
            Fill::NonZero,
            xform,
            c_col,
            None,
            &Circle::new((pill_rect.x0 + 10.0, pill_cy), 3.2),
        );
        scene
            .draw_glyphs(&pf.data)
            .font_size(p_size as f32)
            .transform(xform * Affine::translate((pill_rect.x0 + 18.0, pill_cy + pcap * 0.5)))
            .brush(Color::new([0.96, 0.98, 1.0, c_alpha]))
            .hint(false)
            .draw(Fill::NonZero, pg.into_iter());
    }

    // 10. Compact top-left legend
    if spec.show_legend && !spec.curves.is_empty() {
        let leg_size = 12.0;
        let mut lx = plot_rect.x0 + 12.0;
        let ly = plot_rect.y0 + 12.0;
        let pill_h = 24.0;

        for curve in &spec.curves {
            let (lf, lg, lw, lcap) = fonts.shape_single_line_origin(
                &curve.label,
                &spec.font_family,
                FontWeight::Semibold,
                false,
                leg_size,
                0.3,
            )?;
            let chip_w = lw + 34.0;
            if lx + chip_w > plot_rect.x1 - 8.0 {
                break;
            }
            let chip_rect = Rect::new(lx, ly, lx + chip_w, ly + pill_h);
            let chip_rr = RoundedRect::from_rect(chip_rect, 6.0);
            let c_col = eval_color(&curve.color, frame, alpha);

            scene.fill(
                Fill::NonZero,
                xform,
                Color::new([0.05, 0.09, 0.17, 0.86 * alpha]),
                None,
                &chip_rr,
            );
            scene.stroke(
                &Stroke::new(1.0),
                xform,
                Color::new([0.24, 0.36, 0.54, 0.65 * alpha]),
                None,
                &chip_rr,
            );

            let mut swatch = BezPath::new();
            swatch.move_to((lx + 8.0, ly + pill_h * 0.5));
            swatch.line_to((lx + 21.0, ly + pill_h * 0.5));
            scene.stroke(
                &Stroke::new(3.0).with_caps(Cap::Round),
                xform,
                c_col,
                None,
                &swatch,
            );
            scene
                .draw_glyphs(&lf.data)
                .font_size(leg_size as f32)
                .transform(xform * Affine::translate((lx + 26.0, ly + (pill_h + lcap) * 0.5)))
                .brush(text_col)
                .hint(false)
                .draw(Fill::NonZero, lg.into_iter());

            lx += chip_w + 10.0;
        }
    }

    Ok(())
}

fn sample_polyline_at_x(pts: &[Point], target_x: f64) -> Option<Point> {
    if pts.is_empty() {
        return None;
    }
    if target_x < pts[0].x - 1e-6 || target_x > pts.last()?.x + 1e-6 {
        return None;
    }
    if pts.len() == 1 {
        return Some(pts[0]);
    }
    for w in pts.windows(2) {
        let a = w[0];
        let b = w[1];
        if target_x >= a.x - 1e-6 && target_x <= b.x + 1e-6 {
            let dx = b.x - a.x;
            let t = if dx.abs() < 1e-9 {
                0.0
            } else {
                ((target_x - a.x) / dx).clamp(0.0, 1.0)
            };
            return Some(Point::new(target_x, a.y + (b.y - a.y) * t));
        }
    }
    None
}

// ===========================================================================
// Unit Tests
// ===========================================================================

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ir::{Easing, InterpolateConfig};
    use std::collections::HashMap;

    #[test]
    fn rich_text_draws_mixed_spans_with_decorations() {
        let mut fonts = FontLibrary::new(HashMap::new());
        let mut scene = Scene::new();

        let spec = RichTextSpec {
            spans: vec![
                RichSpan::plain("A hash signs a "),
                RichSpan {
                    text: "spelling".to_string(),
                    font_weight: Some(FontWeight::Bold),
                    color: Some(ColorTrack::Static("#151821".to_string())),
                    highlight_color: Some(ColorTrack::Static("#FFE24A".to_string())),
                    highlight_progress: AnimValue::Constant(1.0),
                    underline_color: Some(ColorTrack::Static("#059669".to_string())),
                    underline_progress: AnimValue::Constant(1.0),
                    ..RichSpan::plain("")
                },
                RichSpan::plain(", never a "),
                RichSpan {
                    text: "meaning".to_string(),
                    font_weight: Some(FontWeight::Bold),
                    italic: Some(true),
                    color: Some(ColorTrack::Static("#DC2626".to_string())),
                    strike_color: Some(ColorTrack::Static("#DC2626".to_string())),
                    strike_progress: AnimValue::Constant(0.85),
                    ..RichSpan::plain("")
                },
                RichSpan::plain("."),
            ],
            font_family: "serif".to_string(),
            font_weight: FontWeight::Regular,
            italic: false,
            font_size: 54.0,
            line_height: 1.28,
            letter_spacing: 0.0,
            color: ColorTrack::Static("#151821".to_string()),
            align: TextAlign::Center,
        };

        let (w, h) = measure_rich_text(&mut fonts, &spec, Some(720.0)).expect("measure rich text");
        assert!(w > 100.0 && h > 50.0, "unexpected dimensions ({w}, {h})");

        draw_rich_text(
            &mut scene,
            &mut fonts,
            Rect::new(40.0, 40.0, 760.0, 320.0),
            &spec,
            24.0,
            30.0,
        )
        .expect("draw rich text");
        assert!(!scene.encoding().is_empty());
    }

    #[test]
    fn stamp_slam_respects_start_frame_and_renders_spring_scale() {
        let mut fonts = FontLibrary::new(HashMap::new());
        let mut scene = Scene::new();

        let spec = StampSlamSpec {
            text: "CANONICAL · 1-TO-1".to_string(),
            start_frame: 18.0,
            color: ColorTrack::Static("#059669".to_string()),
            bg_color: Some(ColorTrack::Static("#ECFDF5E8".to_string())),
            rotate_deg: -7.5,
            font_size: 28.0,
            border_width: 4.5,
            font_family: "mono".to_string(),
            font_weight: FontWeight::Extrabold,
            letter_spacing: 2.0,
            pad_x: 24.0,
            pad_y: 12.0,
            border_radius: 8.0,
            initial_scale: 1.85,
            stiffness: 320.0,
            damping: 20.0,
        };

        let (sw, sh) = measure_stamp_slam(&mut fonts, &spec).expect("measure stamp");
        assert!(sw > 120.0 && sh > 40.0);

        // Before start_frame: should emit nothing
        draw_stamp_slam(
            &mut scene,
            &mut fonts,
            Rect::new(100.0, 100.0, 100.0 + sw, 100.0 + sh),
            &spec,
            10.0,
            30.0,
        )
        .expect("draw stamp before start");
        assert!(scene.encoding().is_empty());

        // After start_frame: should render spring-scaled rotated stamp
        draw_stamp_slam(
            &mut scene,
            &mut fonts,
            Rect::new(100.0, 100.0, 100.0 + sw, 100.0 + sh),
            &spec,
            26.0,
            30.0,
        )
        .expect("draw stamp after start");
        assert!(!scene.encoding().is_empty());
    }

    #[test]
    fn bit_matrix_computes_exact_sha256_avalanche_and_draws() {
        // Real SHA-256 digests of `{"a":1,"b":2}` vs `{"b":2,"a":1}`
        let hex_a = "43258cff783fe7036d8a43033f830adfc60ec037382473548ac742b888292777";
        let hex_b = "3fb75453225c732a76b7899ea2096dda1455189c89817239732182f73fe5a09f";

        assert_eq!(count_flipped_bits(hex_a, hex_b, 256), 131);

        let mut fonts = FontLibrary::new(HashMap::new());
        let mut scene = Scene::new();
        let spec = BitMatrixSpec {
            hex_a: hex_a.to_string(),
            hex_b: hex_b.to_string(),
            rows: 16,
            cols: 16,
            flip_progress: AnimValue::Interpolate(InterpolateConfig {
                input: vec![10.0, 45.0],
                output: vec![0.0, 1.0],
                easing: Easing::EaseInOutCubic,
                clamp: true,
            }),
            cell_gap: 4.0,
            border_radius: 4.0,
            zero_color: default_bit_zero_color(),
            one_color: default_bit_one_color(),
            flip_to_one_color: default_bit_flip_to_one_color(),
            flip_to_zero_color: default_bit_flip_to_zero_color(),
            text_color: default_bit_text_color(),
            readout_color: default_bit_readout_color(),
            font_family: "mono".to_string(),
            show_bits: true,
            show_readout: true,
            show_hex_headers: true,
            label_a: Some("SHA-256(A)".to_string()),
            label_b: Some("SHA-256(B)".to_string()),
            glow: true,
        };

        draw_bit_matrix(
            &mut scene,
            &mut fonts,
            Rect::new(0.0, 0.0, 720.0, 760.0),
            &spec,
            30.0,
            30.0,
        )
        .expect("draw bit matrix");
        assert!(!scene.encoding().is_empty());
    }

    #[test]
    fn log_plot_draws_curves_ticks_and_callouts() {
        let mut fonts = FontLibrary::new(HashMap::new());
        let mut scene = Scene::new();

        let spec = LogPlotSpec {
            x_min_exp: 4,
            x_max_exp: 13,
            y_min_exp: 0,
            y_max_exp: 9,
            curves: vec![
                LogCurve {
                    label: "JSON UTF-8".to_string(),
                    color: ColorTrack::Static("#FB7185".to_string()),
                    points: vec![
                        (1e4, 4.5e0),
                        (1e6, 4.5e2),
                        (1e9, 4.5e5),
                        (1e12, 4.5e8),
                        (1e13, 4.5e9),
                    ],
                    stroke_width: 3.5,
                    dashed: false,
                    show_markers: true,
                    area_fill_alpha: 0.14,
                    callouts: vec![LogCallout {
                        x: 1e12,
                        y: 4.5e8,
                        label: "450 TB JSON".to_string(),
                        color: None,
                        offset: [-82.0, -34.0],
                        reveal_at: None,
                    }],
                },
                LogCurve {
                    label: "Packed Binary".to_string(),
                    color: ColorTrack::Static("#38BDF8".to_string()),
                    points: vec![
                        (1e4, 1.7e0),
                        (1e6, 1.7e2),
                        (1e9, 1.7e5),
                        (1e12, 1.7e8),
                        (1e13, 1.7e9),
                    ],
                    stroke_width: 3.5,
                    dashed: false,
                    show_markers: true,
                    area_fill_alpha: 0.16,
                    callouts: vec![LogCallout {
                        x: 1e12,
                        y: 1.7e8,
                        label: "170 TB PACKED".to_string(),
                        color: None,
                        offset: [-86.0, 34.0],
                        reveal_at: None,
                    }],
                },
            ],
            reveal_progress: AnimValue::Constant(0.85),
            title: Some("WAREHOUSE SCALE FLIP (10^4 -> 10^13 ROWS)".to_string()),
            x_label: Some("ROWS INGESTED".to_string()),
            y_label: Some("STORAGE (MB)".to_string()),
            callouts: Vec::new(),
            crossover_x: Some(1e8),
            crossover_label: Some("SCALE FLIP · 10^8 ROWS".to_string()),
            points_are_log10: false,
            bg_color: default_plot_bg(),
            grid_color: default_plot_grid_color(),
            minor_grid_color: default_plot_minor_grid_color(),
            axis_color: default_plot_axis_color(),
            text_color: default_plot_text_color(),
            font_family: "mono".to_string(),
            show_minor_grid: true,
            show_legend: true,
            border_radius: 14.0,
        };

        draw_log_plot(
            &mut scene,
            &mut fonts,
            Rect::new(20.0, 20.0, 860.0, 560.0),
            &spec,
            45.0,
            30.0,
        )
        .expect("draw log plot");
        assert!(!scene.encoding().is_empty());
    }
}
