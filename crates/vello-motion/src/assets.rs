//! Unified binary asset & raster image store supporting Cowrie `asset://` embedded
//! blobs (fail-closed for untrusted bundles), local PNG/JPEG/WebP files, and built-in
//! procedural cinema textures (blueprint, vintage map, factory door, window grid, wood desk).

use crate::cowrie_bundle::ASSET_URI_PREFIX;
use anyhow::{Context, Result, bail};
use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use vello::peniko::{Blob, ImageAlphaType, ImageData, ImageFormat};

/// Decoded tightly-packed RGBA8 image shared across 2D Vello (`draw_image`) and 3D `wgpu` textures.
#[derive(Clone, Debug)]
pub struct DecodedImage {
    pub width: u32,
    pub height: u32,
    pub rgba: Arc<Vec<u8>>,
    pub peniko: ImageData,
}

impl DecodedImage {
    pub fn from_rgba(width: u32, height: u32, rgba: Vec<u8>) -> Result<Self> {
        let expected = (width as usize)
            .checked_mul(height as usize)
            .and_then(|n| n.checked_mul(4))
            .context("Image dimensions overflowed RGBA buffer size")?;
        if width == 0 || height == 0 || rgba.len() != expected {
            bail!(
                "Invalid RGBA image buffer: {}x{} expected {} bytes, got {}",
                width,
                height,
                expected,
                rgba.len()
            );
        }
        let shared = Arc::new(rgba);
        let blob_arc: Arc<dyn AsRef<[u8]> + Send + Sync> = shared.clone();
        let peniko = ImageData {
            data: Blob::new(blob_arc),
            format: ImageFormat::Rgba8,
            alpha_type: ImageAlphaType::Alpha,
            width,
            height,
        };
        Ok(Self {
            width,
            height,
            rgba: shared,
            peniko,
        })
    }

    pub fn from_encoded_bytes(bytes: &[u8]) -> Result<Self> {
        let reader = image::ImageReader::new(std::io::Cursor::new(bytes))
            .with_guessed_format()
            .context("Failed sniffing raster image format")?;
        let (w, h) = reader
            .into_dimensions()
            .context("Failed reading raster image dimensions")?;
        if w == 0 || h == 0 || w > 8192 || h > 8192 {
            bail!("Raster image dimensions {w}x{h} outside safe bounds (1..=8192)");
        }
        let img = image::load_from_memory(bytes)
            .context("Failed decoding raster image (PNG/JPEG/WebP)")?;
        let rgba8 = img.to_rgba8();
        let (dw, dh) = rgba8.dimensions();
        Self::from_rgba(dw, dh, rgba8.into_raw())
    }
}

/// Runtime asset store holding embedded Cowrie binary blobs, optional IR base directory,
/// and decoded raster image cache.
#[derive(Debug, Clone)]
pub struct AssetLibrary {
    embedded: BTreeMap<String, Vec<u8>>,
    base_dir: Option<PathBuf>,
    allow_external_fs: bool,
    image_cache: HashMap<String, Arc<DecodedImage>>,
}

impl Default for AssetLibrary {
    fn default() -> Self {
        Self::new(BTreeMap::new(), None, true)
    }
}

impl AssetLibrary {
    pub fn new(
        embedded: BTreeMap<String, Vec<u8>>,
        base_dir: Option<PathBuf>,
        allow_external_fs: bool,
    ) -> Self {
        Self {
            embedded,
            base_dir,
            allow_external_fs,
            image_cache: HashMap::new(),
        }
    }

    pub fn embedded_count(&self) -> usize {
        self.embedded.len()
    }

    /// Resolve raw binary bytes from `asset://<name>` or (when trusted) a local file path.
    pub fn load_bytes(&self, src: &str) -> Result<Vec<u8>> {
        if let Some(name) = src.strip_prefix(ASSET_URI_PREFIX) {
            return self
                .embedded
                .get(name)
                .cloned()
                .with_context(|| format!("Embedded Cowrie asset `{src}` not found in bundle"));
        }

        if !self.allow_external_fs {
            bail!(
                "Refused external filesystem asset `{src}` under untrusted/tainted Cowrie trust policy"
            );
        }

        let p = Path::new(src);
        let resolved = if p.is_absolute() {
            p.to_path_buf()
        } else if let Some(base) = &self.base_dir {
            base.join(p)
        } else {
            p.to_path_buf()
        };

        std::fs::read(&resolved)
            .with_context(|| format!("Failed reading asset `{src}` from {}", resolved.display()))
    }

    /// Load and cache a decoded RGBA8 image from `asset://`, `procedural://<kind>`, or disk.
    pub fn load_image(&mut self, src: &str) -> Result<Arc<DecodedImage>> {
        if let Some(cached) = self.image_cache.get(src) {
            return Ok(Arc::clone(cached));
        }

        let decoded = if let Some(proc_spec) = src.strip_prefix("procedural://") {
            synthesize_procedural_texture(proc_spec)?
        } else {
            let bytes = self.load_bytes(src)?;
            DecodedImage::from_encoded_bytes(&bytes)
                .with_context(|| format!("Failed decoding image asset `{src}`"))?
        };

        let arc = Arc::new(decoded);
        self.image_cache.insert(src.to_string(), Arc::clone(&arc));
        Ok(arc)
    }

    /// Load and cache a sepia-graded variant of `src` so constant archival sepia reuses one GPU `Blob::id()`.
    pub fn load_image_sepia(&mut self, src: &str, sepia_amount: f32) -> Result<Arc<DecodedImage>> {
        let amt = sepia_amount.clamp(0.0, 1.0);
        if amt <= 0.01 {
            return self.load_image(src);
        }
        let bucket = (amt * 100.0).round() as u32;
        let key = format!("{src}#sepia:{bucket}");
        if let Some(cached) = self.image_cache.get(&key) {
            return Ok(Arc::clone(cached));
        }
        let base = self.load_image(src)?;
        let graded = apply_sepia_rgba(&base.rgba, amt);
        let decoded = Arc::new(DecodedImage::from_rgba(base.width, base.height, graded)?);
        self.image_cache.insert(key, Arc::clone(&decoded));
        Ok(decoded)
    }

    /// Look up cached or newly decoded image dimensions `(width, height)`.
    pub fn image_dimensions(&mut self, src: &str) -> Option<(u32, u32)> {
        self.load_image(src).ok().map(|img| (img.width, img.height))
    }

    /// Insert a pre-decoded RGBA image directly under a virtual key (useful for tests/procedural props).
    pub fn insert_decoded(&mut self, key: impl Into<String>, img: DecodedImage) {
        self.image_cache.insert(key.into(), Arc::new(img));
    }
}

/// Apply optional archival sepia grading (in-place or cloned) when rendering archival plates.
pub fn apply_sepia_rgba(src: &[u8], amount: f32) -> Vec<u8> {
    let a = amount.clamp(0.0, 1.0);
    if a <= 1e-3 {
        return src.to_vec();
    }
    let mut out = Vec::with_capacity(src.len());
    for px in src.chunks_exact(4) {
        let r = px[0] as f32;
        let g = px[1] as f32;
        let b = px[2] as f32;
        let sr = (0.393 * r + 0.769 * g + 0.189 * b).min(255.0);
        let sg = (0.349 * r + 0.686 * g + 0.168 * b).min(255.0);
        let sb = (0.272 * r + 0.534 * g + 0.131 * b).min(255.0);
        out.push((r + (sr - r) * a).round().clamp(0.0, 255.0) as u8);
        out.push((g + (sg - g) * a).round().clamp(0.0, 255.0) as u8);
        out.push((b + (sb - b) * a).round().clamp(0.0, 255.0) as u8);
        out.push(px[3]);
    }
    out
}

/// Deterministic hash helper for procedural cinema textures.
#[inline]
fn hash2(x: u32, y: u32) -> f32 {
    let mut n = x.wrapping_mul(374_761_393).wrapping_add(y.wrapping_mul(668_265_263));
    n = (n ^ (n >> 13)).wrapping_mul(1_274_126_177);
    ((n ^ (n >> 16)) & 0xFFFF) as f32 / 65535.0
}

#[inline]
fn value_noise(x: f32, y: f32) -> f32 {
    let xi = x.floor() as i32;
    let yi = y.floor() as i32;
    let xf = x - xi as f32;
    let yf = y - yi as f32;
    let u = xf * xf * (3.0 - 2.0 * xf);
    let v = yf * yf * (3.0 - 2.0 * yf);
    let a = hash2(xi as u32, yi as u32);
    let b = hash2((xi + 1) as u32, yi as u32);
    let c = hash2(xi as u32, (yi + 1) as u32);
    let d = hash2((xi + 1) as u32, (yi + 1) as u32);
    (a + (b - a) * u) + ((c + (d - c) * u) - (a + (b - a) * u)) * v
}

#[inline]
fn fbm(x: f32, y: f32) -> f32 {
    let mut sum = 0.0_f32;
    let mut amp = 0.5_f32;
    let mut freq = 1.0_f32;
    for _ in 0..4 {
        sum += amp * value_noise(x * freq, y * freq);
        freq *= 2.07;
        amp *= 0.5;
    }
    sum
}

/// Generate crisp deterministic procedural cinema textures referenced via `procedural://<name>`:
/// - `procedural://window_grid` — warm tungsten industrial studio glass pane wall
/// - `procedural://wood_desk` — warm weathered archival wood workbench/desk
/// - `procedural://topo_map` — vintage Italian topographic parchment map with contour lines
/// - `procedural://blueprint_grid` — vintage drafting vellum/cyanotype mechanical blueprint
/// - `procedural://steel_door_left` / `procedural://steel_door_right` — riveted weathered steel door with frosted wire window + red emblem
/// - `procedural://brushed_metal` — anisotropic brushed steel for mechanical clutches/gears
/// - `procedural://asphalt` — dark reflective asphalt timeline floor
pub fn synthesize_procedural_texture(kind: &str) -> Result<DecodedImage> {
    let name = kind.trim().to_ascii_lowercase();
    match name.as_str() {
        "window_grid" => gen_window_grid(512, 512),
        "wood_desk" => gen_wood_desk(512, 512),
        "topo_map" => gen_topo_map(512, 512),
        "blueprint_grid" | "blueprint" => gen_blueprint(512, 512),
        "steel_door_left" => gen_steel_door(512, 512, true),
        "steel_door_right" => gen_steel_door(512, 512, false),
        "brushed_metal" => gen_brushed_metal(512, 512),
        "asphalt" => gen_asphalt(512, 512),
        other => bail!(
            "Unknown procedural texture `procedural://{other}` (expected window_grid, wood_desk, topo_map, blueprint_grid, steel_door_left, steel_door_right, brushed_metal, asphalt)"
        ),
    }
}

fn gen_window_grid(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let cols = 6.0;
            let rows = 5.0;
            let fx = (u * cols).fract();
            let fy = (v * rows).fract();
            let mullion = fx < 0.08 || fx > 0.92 || fy < 0.09 || fy > 0.91;
            let dust = fbm(u * 14.0, v * 14.0);
            let glow = (1.0 - ((u - 0.35).powi(2) + (v - 0.32).powi(2)).sqrt() * 1.15).clamp(0.15, 1.0);
            let idx = ((y * w + x) * 4) as usize;
            if mullion {
                let m = (24.0 + dust * 14.0) as u8;
                rgba[idx] = m;
                rgba[idx + 1] = (m as f32 * 0.85) as u8;
                rgba[idx + 2] = (m as f32 * 0.72) as u8;
            } else {
                let pane_shade = 0.72 + 0.28 * dust;
                rgba[idx] = (238.0 * glow * pane_shade).clamp(0.0, 255.0) as u8;
                rgba[idx + 1] = (182.0 * glow * pane_shade).clamp(0.0, 255.0) as u8;
                rgba[idx + 2] = (112.0 * glow * pane_shade).clamp(0.0, 255.0) as u8;
            }
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_wood_desk(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let n = fbm(u * 4.0, v * 28.0);
            let rings = ((v * 38.0 + n * 6.5).sin() * 0.5 + 0.5).powf(0.7);
            let plank_seam = ((v * 5.0).fract() < 0.015) as u32;
            let tone = (0.48 + 0.42 * rings) * if plank_seam == 1 { 0.45 } else { 1.0 };
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = (122.0 * tone).clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = (84.0 * tone).clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = (52.0 * tone).clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_topo_map(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let elev = fbm(u * 6.5 + 1.3, v * 6.5 + 2.7);
            let grain = hash2(x, y) * 0.05;
            let contour = ((elev * 18.0).fract() - 0.5).abs() < 0.045;
            let road_dist = ((v - (0.68 - 0.35 * u + 0.04 * (u * 9.0).sin())).abs()).min(
                (u - (0.48 + 0.05 * (v * 8.0).cos())).abs(),
            );
            let road = road_dist < 0.008;
            let grid = (u * 8.0).fract() < 0.008 || (v * 8.0).fract() < 0.008;

            let mut r = 224.0 - elev * 26.0 - grain * 30.0;
            let mut g = 207.0 - elev * 24.0 - grain * 28.0;
            let mut b = 172.0 - elev * 20.0 - grain * 24.0;

            if contour {
                r *= 0.72;
                g *= 0.68;
                b *= 0.62;
            }
            if grid {
                r *= 0.86;
                g *= 0.85;
                b *= 0.84;
            }
            if road {
                r = 165.0;
                g = 62.0;
                b = 48.0;
            }
            // Route connecting two pins (Maranello -> Sant'Agata style red line)
            let dx = u - 0.34;
            let dy = v - 0.62;
            let t = ((dx * 0.32 + dy * -0.34) / (0.32_f32 * 0.32 + 0.34 * 0.34)).clamp(0.0, 1.0);
            let px = 0.34 + t * 0.32;
            let py = 0.62 - t * 0.34;
            let d_route = ((u - px).powi(2) + (v - py).powi(2)).sqrt();
            if d_route < 0.006 {
                r = 215.0;
                g = 38.0;
                b = 34.0;
            }

            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = r.clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = g.clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = b.clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_blueprint(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let paper = fbm(u * 10.0, v * 10.0);
            let minor = (u * 24.0).fract() < 0.025 || (v * 24.0).fract() < 0.025;
            let major = (u * 6.0).fract() < 0.015 || (v * 6.0).fract() < 0.015;
            // Concentric mechanical schematic rings in center
            let dist = ((u - 0.5).powi(2) + (v - 0.5).powi(2)).sqrt();
            let ring = (dist - 0.32).abs() < 0.005
                || (dist - 0.22).abs() < 0.005
                || (dist - 0.11).abs() < 0.004;
            let cross = ((u - 0.5).abs() < 0.003 || (v - 0.5).abs() < 0.003) && dist < 0.38;

            let mut r = 232.0 - paper * 22.0;
            let mut g = 221.0 - paper * 20.0;
            let mut b = 195.0 - paper * 18.0;

            if minor {
                r *= 0.92;
                g *= 0.91;
                b *= 0.89;
            }
            if major {
                r *= 0.82;
                g *= 0.80;
                b *= 0.76;
            }
            if ring || cross {
                r = 38.0;
                g = 34.0;
                b = 30.0;
            }

            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = r.clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = g.clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = b.clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_steel_door(w: u32, h: u32, is_left: bool) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let rust = fbm(u * 12.0 + 3.1, v * 12.0 + 1.7);
            let scratch = hash2(x / 2, y) * 0.08;

            // Steel base color (industrial slate blue-grey with subtle rust streaks)
            let mut r = 74.0 + rust * 28.0 + scratch * 20.0;
            let mut g = 84.0 + rust * 20.0 + scratch * 18.0;
            let mut b = 94.0 + rust * 14.0 + scratch * 18.0;

            // Frosted wire-mesh window rectangle in middle third
            let win_x = if is_left {
                u > 0.22 && u < 0.84
            } else {
                u > 0.16 && u < 0.78
            };
            let win_y = v > 0.44 && v < 0.64;
            if win_x && win_y {
                let diag1 = ((u * 26.0 + v * 26.0).fract() - 0.5).abs() < 0.06;
                let diag2 = ((u * 26.0 - v * 26.0).rem_euclid(1.0) - 0.5).abs() < 0.06;
                if diag1 || diag2 {
                    r = 42.0;
                    g = 38.0;
                    b = 34.0;
                } else {
                    // Warm backlit workshop glow through frosted glass
                    let glow = 0.72 + 0.28 * fbm(u * 8.0, v * 8.0);
                    r = 186.0 * glow;
                    g = 148.0 * glow;
                    b = 96.0 * glow;
                }
            }

            // Red weathered "No Entry" painted circle split across door seam (u=1 for left, u=0 for right)
            let cx = if is_left { 1.0 } else { 0.0 };
            let cy = 0.25;
            let dist = (((u - cx) * 0.55).powi(2) + (v - cy).powi(2)).sqrt();
            if dist < 0.145 && rust < 0.74 {
                let bar = (v - cy).abs() < 0.028 && (u - cx).abs() < 0.18;
                if bar {
                    r = 216.0 - rust * 40.0;
                    g = 210.0 - rust * 38.0;
                    b = 198.0 - rust * 35.0;
                } else {
                    r = 178.0 - rust * 36.0;
                    g = 36.0 + rust * 18.0;
                    b = 32.0 + rust * 16.0;
                }
            }

            // Vertical steel seam / rivet frame
            let border = u < 0.05 || u > 0.95 || v < 0.03 || v > 0.97;
            if border {
                r *= 0.62;
                g *= 0.62;
                b *= 0.64;
            }

            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = r.clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = g.clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = b.clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_brushed_metal(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let streak = fbm(u * 4.0, v * 64.0);
            let val = (148.0 + streak * 72.0).clamp(0.0, 255.0) as u8;
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = val;
            rgba[idx + 1] = val;
            rgba[idx + 2] = (val as f32 * 1.03).min(255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_asphalt(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let n = fbm(u * 22.0, v * 22.0);
            let grit = hash2(x, y) * 18.0;
            let lane = (u - 0.5).abs() < 0.012 && (v * 8.0).fract() < 0.55;
            let idx = ((y * w + x) * 4) as usize;
            if lane {
                rgba[idx] = 218;
                rgba[idx + 1] = 214;
                rgba[idx + 2] = 202;
            } else {
                let c = (34.0 + n * 28.0 + grit).clamp(0.0, 255.0) as u8;
                rgba[idx] = c;
                rgba[idx + 1] = c;
                rgba[idx + 2] = (c as f32 * 1.04).min(255.0) as u8;
            }
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}
