use crate::ir::{FontWeight, TextAlign};
use anyhow::{Context, Result, bail};
use skrifa::instance::{LocationRef, Size};
use skrifa::{FontRef, MetadataProvider};
use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;
use vello::Glyph;
use vello::peniko::{Blob, FontData};

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct FontKey {
    pub family: String,
    pub weight: FontWeight,
    pub italic: bool,
}

#[derive(Clone)]
pub struct LoadedFont {
    pub data: FontData,
}

#[derive(Debug, Clone)]
pub struct ShapedLine {
    pub glyphs: Vec<Glyph>,
    pub width: f64,
    pub baseline_y: f64,
}

#[derive(Debug, Clone)]
pub struct ShapedText {
    pub lines: Vec<ShapedLine>,
    pub width: f64,
    pub height: f64,
    pub ascent: f64,
    pub descent: f64,
    pub cap_height: f64,
    pub line_height: f64,
}

/// Manages system and user-configured TrueType/OpenType fonts and Skrifa text shaping.
pub struct FontLibrary {
    overrides: HashMap<String, String>,
    by_path: HashMap<String, LoadedFont>,
    by_key: HashMap<FontKey, LoadedFont>,
}

impl FontLibrary {
    pub fn new(overrides: HashMap<String, String>) -> Self {
        Self {
            overrides,
            by_path: HashMap::new(),
            by_key: HashMap::new(),
        }
    }

    pub fn resolve(&mut self, family: &str, weight: FontWeight, italic: bool) -> Result<LoadedFont> {
        let key = FontKey {
            family: family.to_string(),
            weight,
            italic,
        };
        if let Some(found) = self.by_key.get(&key) {
            return Ok(found.clone());
        }

        let path = self.find_font_path(family, weight, italic)?;
        let loaded = if let Some(cached) = self.by_path.get(&path) {
            cached.clone()
        } else {
            let bytes = std::fs::read(&path)
                .with_context(|| format!("Failed to read font file at {path}"))?;
            // Validate font parses cleanly with Skrifa before caching.
            let _ = FontRef::from_index(&bytes, 0)
                .with_context(|| format!("Invalid TTF/OTF font file at {path}"))?;
            let blob = Blob::new(Arc::new(bytes));
            let font = LoadedFont {
                data: FontData::new(blob, 0),
            };
            self.by_path.insert(path.clone(), font.clone());
            font
        };

        self.by_key.insert(key, loaded.clone());
        Ok(loaded)
    }

    fn find_font_path(&self, family: &str, weight: FontWeight, italic: bool) -> Result<String> {
        // 1. Direct file path in `family`
        if (family.starts_with('/') || family.ends_with(".ttf") || family.ends_with(".otf"))
            && Path::new(family).exists()
        {
            return Ok(family.to_string());
        }

        // 2. Explicit overrides from `scene.fonts`
        let weight_str = match weight {
            FontWeight::Light => "light",
            FontWeight::Regular => "regular",
            FontWeight::Medium => "medium",
            FontWeight::Semibold => "semibold",
            FontWeight::Bold => "bold",
            FontWeight::Extrabold => "extrabold",
        };
        let lookup_keys = if italic {
            vec![
                format!("{family}-{weight_str}-italic"),
                format!("{family}-italic"),
                format!("{family}-{weight_str}"),
                family.to_string(),
            ]
        } else {
            vec![
                format!("{family}-{weight_str}"),
                family.to_string(),
            ]
        };
        for k in lookup_keys {
            if let Some(p) = self.overrides.get(&k)
                && Path::new(p).exists()
            {
                return Ok(p.clone());
            }
        }

        // 3. Semantic system font resolution across common Linux font installations
        let candidates = candidate_paths(family, weight, italic);
        for path in candidates {
            if Path::new(&path).exists() {
                return Ok(path);
            }
        }

        bail!(
            "Could not locate a system font for family='{family}', weight={weight:?}, italic={italic}. \
             Specify an explicit font path in `scene.fonts`."
        )
    }

    /// Measure and lay out multi-line text with optional word wrapping.
    pub fn shape_text(
        &mut self,
        text: &str,
        family: &str,
        weight: FontWeight,
        italic: bool,
        font_size: f64,
        line_height_mult: f64,
        letter_spacing: f64,
        align: TextAlign,
        max_width: Option<f64>,
    ) -> Result<(LoadedFont, ShapedText)> {
        let loaded = self.resolve(family, weight, italic)?;
        let font_ref = FontRef::from_index(loaded.data.data.as_ref(), loaded.data.index)
            .context("Failed to create Skrifa FontRef")?;

        let size = Size::new(font_size as f32);
        let loc = LocationRef::default();
        let metrics = font_ref.metrics(size, loc);
        let charmap = font_ref.charmap();
        let glyph_metrics = font_ref.glyph_metrics(size, loc);

        let ascent = metrics.ascent as f64;
        let descent = (-metrics.descent).max(0.0) as f64;
        let cap_height = metrics
            .cap_height
            .map(|v| v as f64)
            .unwrap_or(ascent * 0.72);
        let line_height = (font_size * line_height_mult).max(ascent + descent);

        let measure_str = |s: &str| -> f64 {
            let mut x = 0.0_f64;
            let mut prev_any = false;
            for ch in s.chars() {
                if prev_any {
                    x += letter_spacing;
                }
                let gid = charmap.map(ch).unwrap_or_default();
                x += glyph_metrics.advance_width(gid).unwrap_or(0.0) as f64;
                prev_any = true;
            }
            x
        };

        // Split paragraphs & wrap words if `max_width` is constrained.
        let mut raw_lines: Vec<String> = Vec::new();
        for para in text.split('\n') {
            if para.is_empty() {
                raw_lines.push(String::new());
                continue;
            }
            if let Some(limit) = max_width
                && limit.is_finite()
                && limit > 0.0
            {
                let mut current = String::new();
                for word in para.split_whitespace() {
                    if current.is_empty() {
                        current.push_str(word);
                    } else {
                        let candidate = format!("{current} {word}");
                        if measure_str(&candidate) <= limit + 0.5 {
                            current = candidate;
                        } else {
                            raw_lines.push(current);
                            current = word.to_string();
                        }
                    }
                }
                if !current.is_empty() {
                    raw_lines.push(current);
                }
            } else {
                raw_lines.push(para.to_string());
            }
        }
        if raw_lines.is_empty() {
            raw_lines.push(String::new());
        }

        let mut max_line_w = 0.0_f64;
        let mut line_widths = Vec::with_capacity(raw_lines.len());
        for line in &raw_lines {
            let w = measure_str(line);
            if w > max_line_w {
                max_line_w = w;
            }
            line_widths.push(w);
        }

        let container_w = max_width
            .filter(|w| w.is_finite() && *w > 0.0)
            .map(|w| w.max(max_line_w))
            .unwrap_or(max_line_w);

        let leading_pad = ((line_height - (ascent + descent)) * 0.5).max(0.0);
        let mut shaped_lines = Vec::with_capacity(raw_lines.len());

        for (idx, line) in raw_lines.iter().enumerate() {
            let lw = line_widths[idx];
            let x_offset = match align {
                TextAlign::Left => 0.0,
                TextAlign::Center => ((container_w - lw) * 0.5).max(0.0),
                TextAlign::Right => (container_w - lw).max(0.0),
            };
            let baseline_y = leading_pad + ascent + (idx as f64) * line_height;
            let mut pen_x = x_offset;
            let mut glyphs = Vec::with_capacity(line.len());
            let mut prev_any = false;
            for ch in line.chars() {
                if prev_any {
                    pen_x += letter_spacing;
                }
                let gid = charmap.map(ch).unwrap_or_default();
                let adv = glyph_metrics.advance_width(gid).unwrap_or(0.0) as f64;
                glyphs.push(Glyph {
                    id: gid.to_u32(),
                    x: pen_x as f32,
                    y: baseline_y as f32,
                });
                pen_x += adv;
                prev_any = true;
            }
            shaped_lines.push(ShapedLine {
                glyphs,
                width: lw,
                baseline_y,
            });
        }

        let total_height = (raw_lines.len() as f64) * line_height;

        Ok((
            loaded,
            ShapedText {
                lines: shaped_lines,
                width: max_line_w,
                height: total_height,
                ascent,
                descent,
                cap_height,
                line_height,
            },
        ))
    }

    /// Shape a single line of text with baseline at `y = 0.0` (useful for optical centering in badges/cells).
    pub fn shape_single_line_origin(
        &mut self,
        text: &str,
        family: &str,
        weight: FontWeight,
        italic: bool,
        font_size: f64,
        letter_spacing: f64,
    ) -> Result<(LoadedFont, Vec<Glyph>, f64, f64)> {
        let loaded = self.resolve(family, weight, italic)?;
        let font_ref = FontRef::from_index(loaded.data.data.as_ref(), loaded.data.index)
            .context("Failed to create Skrifa FontRef")?;
        let size = Size::new(font_size as f32);
        let loc = LocationRef::default();
        let metrics = font_ref.metrics(size, loc);
        let charmap = font_ref.charmap();
        let glyph_metrics = font_ref.glyph_metrics(size, loc);

        let cap_height = metrics
            .cap_height
            .map(|v| v as f64)
            .unwrap_or(metrics.ascent as f64 * 0.72);

        let mut pen_x = 0.0_f64;
        let mut glyphs = Vec::with_capacity(text.len());
        let mut prev_any = false;
        for ch in text.chars() {
            if prev_any {
                pen_x += letter_spacing;
            }
            let gid = charmap.map(ch).unwrap_or_default();
            let adv = glyph_metrics.advance_width(gid).unwrap_or(0.0) as f64;
            glyphs.push(Glyph {
                id: gid.to_u32(),
                x: pen_x as f32,
                y: 0.0,
            });
            pen_x += adv;
            prev_any = true;
        }
        Ok((loaded, glyphs, pen_x, cap_height))
    }
}

fn candidate_paths(family: &str, weight: FontWeight, italic: bool) -> Vec<String> {
    let f = family.to_ascii_lowercase();
    let mut out = Vec::new();

    let inter_weight = match weight {
        FontWeight::Light => "Light",
        FontWeight::Regular => "Regular",
        FontWeight::Medium => "Medium",
        FontWeight::Semibold => "SemiBold",
        FontWeight::Bold => "Bold",
        FontWeight::Extrabold => "ExtraBold",
    };
    let inter_suffix = if italic {
        if matches!(weight, FontWeight::Regular) {
            "Italic".to_string()
        } else {
            format!("{inter_weight}Italic")
        }
    } else {
        inter_weight.to_string()
    };

    let bold = matches!(
        weight,
        FontWeight::Semibold | FontWeight::Bold | FontWeight::Extrabold
    );

    if f == "serif" || f == "editorial" || f == "stix" || f == "caladea" {
        // STIX Two Text (editorial/math serif)
        let stix_w = match (weight, italic) {
            (FontWeight::Bold | FontWeight::Extrabold, true) => "BoldItalic",
            (FontWeight::Bold | FontWeight::Extrabold, false) => "Bold",
            (FontWeight::Semibold, true) => "SemiBoldItalic",
            (FontWeight::Semibold, false) => "SemiBold",
            (FontWeight::Medium, true) => "MediumItalic",
            (FontWeight::Medium, false) => "Medium",
            (_, true) => "Italic",
            (_, false) => "Regular",
        };
        out.push(format!("/usr/share/fonts/stix-fonts/STIXTwoText-{stix_w}.otf"));
        // Caladea (Cambria metric editorial serif)
        let cal_w = match (bold, italic) {
            (true, true) => "BoldItalic",
            (true, false) => "Bold",
            (false, true) => "Italic",
            (false, false) => "Regular",
        };
        out.push(format!(
            "/usr/share/fonts/google-crosextra-caladea-fonts/Caladea-{cal_w}.ttf"
        ));
        out.push(format!(
            "/usr/share/fonts/liberation-serif-fonts/LiberationSerif-{cal_w}.ttf"
        ));
        out.push("/usr/share/fonts/liberation-serif-fonts/LiberationSerif-Regular.ttf".into());
    } else if f == "mono" || f == "code" || f == "monospace" {
        let scp_w = match (weight, italic) {
            (FontWeight::Extrabold, true) => "BlackIt",
            (FontWeight::Extrabold, false) => "Black",
            (FontWeight::Bold, true) => "BoldIt",
            (FontWeight::Bold, false) => "Bold",
            (FontWeight::Semibold, true) => "SemiboldIt",
            (FontWeight::Semibold, false) => "Semibold",
            (FontWeight::Medium, true) => "MediumIt",
            (FontWeight::Medium, false) => "Medium",
            (FontWeight::Light, true) => "LightIt",
            (FontWeight::Light, false) => "Light",
            (FontWeight::Regular, true) => "It",
            (FontWeight::Regular, false) => "Regular",
        };
        out.push(format!(
            "/usr/share/fonts/adobe-source-code-pro-fonts/SourceCodePro-{scp_w}.otf"
        ));
        let dv_w = match (bold, italic) {
            (true, true) => "-BoldOblique",
            (true, false) => "-Bold",
            (false, true) => "-Oblique",
            (false, false) => "",
        };
        out.push(format!(
            "/usr/share/fonts/dejavu-sans-mono-fonts/DejaVuSansMono{dv_w}.ttf"
        ));
        let lib_w = match (bold, italic) {
            (true, true) => "BoldItalic",
            (true, false) => "Bold",
            (false, true) => "Italic",
            (false, false) => "Regular",
        };
        out.push(format!(
            "/usr/share/fonts/liberation-mono-fonts/LiberationMono-{lib_w}.ttf"
        ));
        out.push(format!(
            "/usr/share/fonts/adwaita-mono-fonts/AdwaitaMono-{lib_w}.ttf"
        ));
    } else if f == "display" {
        out.push(format!(
            "/usr/share/fonts/rsms-inter-fonts/InterDisplay-{inter_suffix}.ttf"
        ));
        out.push(format!(
            "/usr/share/fonts/redhat/RedHatDisplay-{inter_suffix}.otf"
        ));
        out.push(format!(
            "/usr/share/fonts/julietaula-montserrat-fonts/Montserrat-{inter_suffix}.otf"
        ));
        out.push(format!(
            "/usr/share/fonts/rsms-inter-fonts/Inter-{inter_suffix}.ttf"
        ));
    }

    // Default / sans fallbacks (Inter -> Liberation Sans -> Carlito -> FreeSans)
    out.push(format!(
        "/usr/share/fonts/rsms-inter-fonts/Inter-{inter_suffix}.ttf"
    ));
    let lib_w = match (bold, italic) {
        (true, true) => "BoldItalic",
        (true, false) => "Bold",
        (false, true) => "Italic",
        (false, false) => "Regular",
    };
    out.push(format!(
        "/usr/share/fonts/liberation-sans-fonts/LiberationSans-{lib_w}.ttf"
    ));
    out.push(format!(
        "/usr/share/fonts/google-carlito-fonts/Carlito-{lib_w}.ttf"
    ));
    out.push("/usr/share/fonts/liberation-sans-fonts/LiberationSans-Regular.ttf".into());
    out.push("/usr/share/fonts/gnu-free/FreeSans.ttf".into());
    out
}
