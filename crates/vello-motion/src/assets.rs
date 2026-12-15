//! Unified binary asset, raster image, Radiance `.hdr` float32 HDRI, and FFmpeg video-clip
//! store supporting Cowrie `asset://` embedded blobs (fail-closed for untrusted bundles),
//! local PNG/JPEG/WebP/`.hdr`/`.mp4`/`.mov`/`.webm`/`.mkv` files, and built-in procedural
//! cinema textures (blueprint, vintage map, factory door, window grid, wood desk, HDRI).

use crate::cowrie_bundle::ASSET_URI_PREFIX;
use crate::video_clip::{VideoClipCache, VideoUriSpec, is_video_uri, parse_video_uri};
use anyhow::{Context, Result, bail};
use std::collections::{BTreeMap, HashMap};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use vello::peniko::{Blob, ImageAlphaType, ImageData, ImageFormat};

static EMBEDDED_VIDEO_SEQ: AtomicU64 = AtomicU64::new(0);

#[derive(Debug)]
struct TempEmbeddedVideo {
    path: PathBuf,
}

impl Drop for TempEmbeddedVideo {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.path);
    }
}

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

/// Decoded linear float32 Radiance `.hdr` (RGBE / XYZE) HDRI environment map.
/// Preserves unbounded linear radiance highlights (`> 1.0`) for true `Rgba16Float` IBL.
#[derive(Clone, Debug)]
pub struct DecodedHdrImage {
    pub width: u32,
    pub height: u32,
    /// Tightly-packed linear HDR RGBA float32 pixels (`width * height * 4` floats, alpha = `1.0`).
    pub rgba_f32: Arc<Vec<f32>>,
}

/// Returns `true` if `src` ends with a Radiance HDR extension (`.hdr` or `.pic`, case-insensitive).
pub fn is_hdr_uri(src: &str) -> bool {
    let trimmed = src.trim();
    if trimmed.is_empty() || trimmed.starts_with("procedural://") {
        return false;
    }
    let clean = trimmed
        .split('#')
        .next()
        .unwrap_or(trimmed)
        .split('?')
        .next()
        .unwrap_or(trimmed);
    Path::new(clean)
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("hdr"))
}

/// Returns `true` if raw bytes begin with a Radiance RGBE header magic (`#?RADIANCE` or `#?RGBE`).
pub fn is_hdr_bytes(bytes: &[u8]) -> bool {
    bytes.starts_with(b"#?RADIANCE") || bytes.starts_with(b"#?RGBE")
}

/// Convert an IEEE-754 binary32 `f32` to IEEE-754 binary16 (`f16`) bits (`u16`).
/// Clamps overflow to finite `65504.0` (`0x7BFF`) and maps NaN to `0.0` so GPU bilinear
/// filtering of `Rgba16Float` HDRI textures never introduces `Inf`/`NaN` artifacts.
#[inline]
pub fn f32_to_f16(val: f32) -> u16 {
    if !val.is_finite() {
        return if val.is_nan() {
            0
        } else if val.is_sign_negative() {
            0xFBFF
        } else {
            0x7BFF
        };
    }
    let bits = val.to_bits();
    let sign = ((bits >> 16) & 0x8000) as u16;
    let exp = ((bits >> 23) & 0xFF) as i32;
    let mant = bits & 0x007F_FFFF;

    if exp == 0 {
        return sign;
    }

    let unbiased = exp - 127;
    if unbiased > 15 {
        return sign | 0x7BFF;
    }
    if unbiased < -14 {
        if unbiased < -24 {
            return sign;
        }
        let full_mant = mant | 0x0080_0000;
        let shift = (-14 - unbiased) as u32 + 13;
        let half_mant = full_mant >> shift;
        let rem = full_mant & ((1u32 << shift) - 1);
        let half_bit = 1u32 << (shift - 1);
        let rounded = if rem > half_bit || (rem == half_bit && (half_mant & 1) != 0) {
            half_mant + 1
        } else {
            half_mant
        };
        return sign | (rounded as u16);
    }

    let h_exp = ((unbiased + 15) as u32) << 10;
    let h_mant = mant >> 13;
    let rem = mant & 0x1FFF;
    let rounded = if rem > 0x1000 || (rem == 0x1000 && (h_mant & 1) != 0) {
        h_exp + h_mant + 1
    } else {
        h_exp + h_mant
    };
    if rounded >= 0x7C00 {
        sign | 0x7BFF
    } else {
        sign | (rounded as u16)
    }
}

impl DecodedHdrImage {
    /// Zero-dependency parser for Radiance RGBE/XYZE `.hdr` files supporting uncompressed,
    /// old-style RLE, and new-style adaptive channel-separated RLE scanlines.
    pub fn from_hdr_bytes(bytes: &[u8]) -> Result<Self> {
        if !is_hdr_bytes(bytes) {
            bail!("Invalid Radiance HDR magic: expected `#?RADIANCE` or `#?RGBE`");
        }

        let mut pos = 0usize;
        let read_line = |pos: &mut usize| -> Result<&[u8]> {
            if *pos >= bytes.len() {
                bail!("Unexpected EOF while parsing Radiance HDR header");
            }
            let start = *pos;
            while *pos < bytes.len() && bytes[*pos] != b'\n' {
                *pos += 1;
            }
            let mut end = *pos;
            if *pos < bytes.len() && bytes[*pos] == b'\n' {
                *pos += 1;
            }
            if end > start && bytes[end - 1] == b'\r' {
                end -= 1;
            }
            Ok(&bytes[start..end])
        };

        // First line is the `#?RADIANCE` / `#?RGBE` signature
        let _magic = read_line(&mut pos)?;

        let mut is_xyze = false;
        let mut saw_empty = false;
        for _ in 0..256 {
            let line = read_line(&mut pos)?;
            if line.is_empty() {
                saw_empty = true;
                break;
            }
            if line[0] == b'#' {
                continue;
            }
            if let Ok(text) = std::str::from_utf8(line) {
                let trimmed = text.trim();
                if let Some(fmt_val) = trimmed
                    .strip_prefix("FORMAT=")
                    .or_else(|| trimmed.strip_prefix("format="))
                {
                    let fmt_lc = fmt_val.trim().to_ascii_lowercase();
                    match fmt_lc.as_str() {
                        "32-bit_rle_rgbe" => is_xyze = false,
                        "32-bit_rle_xyze" => is_xyze = true,
                        other => bail!("Unsupported Radiance HDR FORMAT `{other}`"),
                    }
                }
            }
        }
        if !saw_empty {
            bail!("Radiance HDR header missing terminating empty line");
        }

        let res_line = read_line(&mut pos)?;
        let res_str = std::str::from_utf8(res_line)
            .context("Radiance HDR resolution line is not valid UTF-8")?;
        let parts: Vec<&str> = res_str.split_whitespace().collect();
        if parts.len() != 4 {
            bail!("Invalid Radiance HDR resolution line `{res_str}` (expected `-Y <H> +X <W>`)");
        }

        let (flip_y, flip_x, height, width) = match (parts[0], parts[2]) {
            ("-Y", "+X") => (false, false, parts[1].parse::<u32>(), parts[3].parse::<u32>()),
            ("+Y", "+X") => (true, false, parts[1].parse::<u32>(), parts[3].parse::<u32>()),
            ("-Y", "-X") => (false, true, parts[1].parse::<u32>(), parts[3].parse::<u32>()),
            ("+Y", "-X") => (true, true, parts[1].parse::<u32>(), parts[3].parse::<u32>()),
            (a, b) => bail!("Unsupported Radiance HDR axis orientation `{a} ... {b}`"),
        };
        let height = height.context("Invalid Radiance HDR height")?;
        let width = width.context("Invalid Radiance HDR width")?;
        if width == 0 || height == 0 || width > 16384 || height > 16384 {
            bail!("Radiance HDR dimensions {width}x{height} outside safe bounds (1..=16384)");
        }
        let pixel_count = (width as usize)
            .checked_mul(height as usize)
            .context("Radiance HDR pixel count overflowed")?;
        if pixel_count > 64_000_000 {
            bail!("Radiance HDR pixel count {pixel_count} exceeds 64M safe bound");
        }

        let mut rgba_f32 = vec![0.0_f32; pixel_count * 4];
        let w_usize = width as usize;
        let mut scanline = vec![0u8; w_usize * 4]; // interleaved RGBE for one scanline

        for row in 0..(height as usize) {
            if pos + 4 > bytes.len() {
                bail!("Truncated Radiance HDR scanline at row {row}/{height}");
            }
            let b0 = bytes[pos];
            let b1 = bytes[pos + 1];
            let b2 = bytes[pos + 2];
            let b3 = bytes[pos + 3];
            let is_new_rle = width >= 8
                && width <= 32767
                && b0 == 2
                && b1 == 2
                && (b2 & 0x80) == 0
                && (((b2 as u32) << 8) | (b3 as u32)) == width;

            if is_new_rle {
                pos += 4;
                for ch in 0..4usize {
                    let mut x = 0usize;
                    while x < w_usize {
                        if pos >= bytes.len() {
                            bail!("Truncated Radiance HDR RLE channel {ch} at row {row}");
                        }
                        let code = bytes[pos];
                        pos += 1;
                        if code > 128 {
                            let count = (code - 128) as usize;
                            if pos >= bytes.len() || x + count > w_usize {
                                bail!("Invalid Radiance HDR RLE run length at row {row} ch {ch}");
                            }
                            let val = bytes[pos];
                            pos += 1;
                            for i in 0..count {
                                scanline[(x + i) * 4 + ch] = val;
                            }
                            x += count;
                        } else if code > 0 {
                            let count = code as usize;
                            if pos + count > bytes.len() || x + count > w_usize {
                                bail!("Invalid Radiance HDR RLE literal length at row {row} ch {ch}");
                            }
                            for i in 0..count {
                                scanline[(x + i) * 4 + ch] = bytes[pos + i];
                            }
                            pos += count;
                            x += count;
                        } else {
                            bail!("Invalid zero RLE count in Radiance HDR row {row} ch {ch}");
                        }
                    }
                }
            } else {
                // Uncompressed or old-style RLE scanline
                scanline[0] = b0;
                scanline[1] = b1;
                scanline[2] = b2;
                scanline[3] = b3;
                pos += 4;
                let mut x = 1usize;
                let mut rshift = 0u32;
                while x < w_usize {
                    if pos + 4 > bytes.len() {
                        bail!("Truncated uncompressed Radiance HDR row {row} at col {x}");
                    }
                    let r = bytes[pos];
                    let g = bytes[pos + 1];
                    let b = bytes[pos + 2];
                    let e = bytes[pos + 3];
                    pos += 4;
                    if r == 1 && g == 1 && b == 1 {
                        let count = (e as usize).checked_shl(rshift).unwrap_or(usize::MAX);
                        if count == 0 || x + count > w_usize {
                            bail!("Invalid old-style Radiance HDR RLE run at row {row} col {x}");
                        }
                        let prev = [
                            scanline[(x - 1) * 4],
                            scanline[(x - 1) * 4 + 1],
                            scanline[(x - 1) * 4 + 2],
                            scanline[(x - 1) * 4 + 3],
                        ];
                        for i in 0..count {
                            let dst = (x + i) * 4;
                            scanline[dst..dst + 4].copy_from_slice(&prev);
                        }
                        x += count;
                        rshift = rshift.saturating_add(8);
                    } else {
                        let dst = x * 4;
                        scanline[dst] = r;
                        scanline[dst + 1] = g;
                        scanline[dst + 2] = b;
                        scanline[dst + 3] = e;
                        x += 1;
                        rshift = 0;
                    }
                }
            }

            let dst_y = if flip_y {
                (height as usize - 1) - row
            } else {
                row
            };
            for col in 0..w_usize {
                let src = col * 4;
                let r_b = scanline[src];
                let g_b = scanline[src + 1];
                let b_b = scanline[src + 2];
                let e_b = scanline[src + 3];

                let (mut r, mut g, mut b) = if e_b == 0 {
                    (0.0_f32, 0.0_f32, 0.0_f32)
                } else {
                    let scale = 2.0_f32.powi((e_b as i32) - 136);
                    (r_b as f32 * scale, g_b as f32 * scale, b_b as f32 * scale)
                };

                if is_xyze {
                    // Convert CIE XYZ radiance to linear Rec.709 / sRGB primaries
                    let (x, y, z) = (r, g, b);
                    r = (3.2404542 * x - 1.5371385 * y - 0.4985314 * z).max(0.0);
                    g = (-0.9692660 * x + 1.8760108 * y + 0.0415560 * z).max(0.0);
                    b = (0.0556434 * x - 0.2040259 * y + 1.0572252 * z).max(0.0);
                }

                let dst_x = if flip_x { (w_usize - 1) - col } else { col };
                let out_idx = (dst_y * w_usize + dst_x) * 4;
                rgba_f32[out_idx] = r;
                rgba_f32[out_idx + 1] = g;
                rgba_f32[out_idx + 2] = b;
                rgba_f32[out_idx + 3] = 1.0;
            }
        }

        Ok(Self {
            width,
            height,
            rgba_f32: Arc::new(rgba_f32),
        })
    }

    /// Pack linear HDR pixels into tightly-packed little-endian `Rgba16Float` bytes
    /// (`width * height * 8` bytes) for direct `wgpu::TextureFormat::Rgba16Float` upload.
    pub fn to_rgba16f_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.rgba_f32.len() * 2);
        for px in self.rgba_f32.chunks_exact(4) {
            let r = if px[0].is_finite() { px[0].clamp(0.0, 65504.0) } else { 0.0 };
            let g = if px[1].is_finite() { px[1].clamp(0.0, 65504.0) } else { 0.0 };
            let b = if px[2].is_finite() { px[2].clamp(0.0, 65504.0) } else { 0.0 };
            out.extend_from_slice(&f32_to_f16(r).to_le_bytes());
            out.extend_from_slice(&f32_to_f16(g).to_le_bytes());
            out.extend_from_slice(&f32_to_f16(b).to_le_bytes());
            out.extend_from_slice(&0x3C00_u16.to_le_bytes()); // 1.0f16 alpha
        }
        out
    }

    /// Reinhard-tonemapped sRGB RGBA8 fallback for displaying an `.hdr` image in 2D contexts.
    pub fn to_tonemapped_rgba8(&self) -> Result<DecodedImage> {
        let mut rgba = Vec::with_capacity(self.rgba_f32.len());
        for px in self.rgba_f32.chunks_exact(4) {
            for c in &px[..3] {
                let lin = if c.is_finite() { c.max(0.0) } else { 0.0 };
                let tm = lin / (1.0 + lin);
                let srgb = tm.powf(1.0 / 2.2);
                rgba.push((srgb * 255.0).round().clamp(0.0, 255.0) as u8);
            }
            rgba.push(255);
        }
        DecodedImage::from_rgba(self.width, self.height, rgba)
    }
}

/// Runtime asset store holding embedded Cowrie binary blobs, optional IR base directory,
/// decoded raster image cache, Radiance `.hdr` float32 cache, and FFmpeg video-clip cache.
#[derive(Debug, Clone)]
pub struct AssetLibrary {
    embedded: BTreeMap<String, Vec<u8>>,
    base_dir: Option<PathBuf>,
    allow_external_fs: bool,
    image_cache: HashMap<String, Arc<DecodedImage>>,
    hdr_cache: HashMap<String, Arc<DecodedHdrImage>>,
    video_cache: VideoClipCache,
    embedded_video_files: HashMap<String, Arc<TempEmbeddedVideo>>,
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
            hdr_cache: HashMap::new(),
            video_cache: VideoClipCache::default(),
            embedded_video_files: HashMap::new(),
        }
    }

    pub fn embedded_count(&self) -> usize {
        self.embedded.len()
    }

    pub fn allow_external_fs(&self) -> bool {
        self.allow_external_fs
    }

    /// Resolve a trusted external path relative to `base_dir` (enforces `allow_external_fs`).
    fn resolve_external_path(&self, raw_path: &str, display_src: &str) -> Result<PathBuf> {
        if !self.allow_external_fs {
            bail!(
                "Refused external filesystem asset `{display_src}` under untrusted/tainted Cowrie trust policy"
            );
        }
        let p = Path::new(raw_path);
        Ok(if p.is_absolute() {
            p.to_path_buf()
        } else if let Some(base) = &self.base_dir {
            base.join(p)
        } else {
            p.to_path_buf()
        })
    }

    /// Resolve a video URI (`video://...`, `asset://clip.mp4`, or filesystem path) into a local
    /// file path decodable by `ffmpeg`, enforcing `allow_external_fs` (fail-closed for untrusted
    /// Cowrie bundles!).
    fn resolve_video_path(&mut self, src: &str) -> Result<(PathBuf, VideoUriSpec)> {
        let spec = parse_video_uri(src);
        if let Some(name) = spec.path.strip_prefix(ASSET_URI_PREFIX) {
            if let Some(existing) = self.embedded_video_files.get(name) {
                return Ok((existing.path.clone(), spec));
            }
            let bytes = self
                .embedded
                .get(name)
                .with_context(|| format!("Embedded Cowrie video asset `{src}` not found in bundle"))?;
            let ext = Path::new(name)
                .extension()
                .and_then(|e| e.to_str())
                .filter(|e| e.chars().all(|c| c.is_ascii_alphanumeric()))
                .unwrap_or("mp4");
            let base_tmp = if Path::new("/var/tmp").is_dir() {
                PathBuf::from("/var/tmp/vello-motion-video-embedded")
            } else {
                std::env::temp_dir().join("vello-motion-video-embedded")
            };
            std::fs::create_dir_all(&base_tmp).with_context(|| {
                format!(
                    "Failed creating temp directory for embedded video asset {}",
                    base_tmp.display()
                )
            })?;
            let seq = EMBEDDED_VIDEO_SEQ.fetch_add(1, Ordering::Relaxed);
            let tmp_path = base_tmp.join(format!("emb_{}_{}.{}", std::process::id(), seq, ext));
            std::fs::write(&tmp_path, bytes).with_context(|| {
                format!("Failed materializing embedded video asset `{src}`")
            })?;
            let guard = Arc::new(TempEmbeddedVideo {
                path: tmp_path.clone(),
            });
            self.embedded_video_files.insert(name.to_string(), guard);
            return Ok((tmp_path, spec));
        }

        let resolved = self.resolve_external_path(&spec.path, src)?;
        Ok((resolved, spec))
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

        let resolved = self.resolve_external_path(src, src)?;
        std::fs::read(&resolved)
            .with_context(|| format!("Failed reading asset `{src}` from {}", resolved.display()))
    }

    /// Load and cache a decoded linear float32 Radiance `.hdr` HDRI image.
    pub fn load_hdr_image(&mut self, src: &str) -> Result<Arc<DecodedHdrImage>> {
        if let Some(cached) = self.hdr_cache.get(src) {
            return Ok(Arc::clone(cached));
        }
        let bytes = self.load_bytes(src)?;
        let decoded = DecodedHdrImage::from_hdr_bytes(&bytes)
            .with_context(|| format!("Failed decoding Radiance HDR asset `{src}`"))?;
        let arc = Arc::new(decoded);
        self.hdr_cache.insert(src.to_string(), Arc::clone(&arc));
        Ok(arc)
    }

    /// Return `Ok(Some(hdr))` if `src` is a Radiance `.hdr` file (detected by `.hdr` extension
    /// or `#?RADIANCE` / `#?RGBE` magic header), or `Ok(None)` for 8-bit/procedural assets.
    pub fn try_load_hdr_image(&mut self, src: &str) -> Result<Option<Arc<DecodedHdrImage>>> {
        if src.starts_with("procedural://") || is_video_uri(src) {
            return Ok(None);
        }
        if let Some(cached) = self.hdr_cache.get(src) {
            return Ok(Some(Arc::clone(cached)));
        }
        if is_hdr_uri(src) {
            return Ok(Some(self.load_hdr_image(src)?));
        }
        if let Some(name) = src.strip_prefix(ASSET_URI_PREFIX) {
            if let Some(blob) = self.embedded.get(name)
                && is_hdr_bytes(blob)
            {
                return Ok(Some(self.load_hdr_image(src)?));
            }
            return Ok(None);
        }
        if self.allow_external_fs {
            let resolved = self.resolve_external_path(src, src)?;
            if let Ok(mut f) = std::fs::File::open(&resolved) {
                use std::io::Read;
                let mut magic = [0u8; 10];
                if let Ok(n) = f.read(&mut magic)
                    && is_hdr_bytes(&magic[..n])
                {
                    return Ok(Some(self.load_hdr_image(src)?));
                }
            }
        }
        Ok(None)
    }

    /// Probe bounded `(width, height)` of a video clip via `ffprobe` (cached).
    pub fn video_dimensions(&mut self, src: &str) -> Result<(u32, u32)> {
        let (path, _) = self.resolve_video_path(src)?;
        let meta = self.video_cache.probe_path(&path)?;
        Ok((meta.out_width, meta.out_height))
    }

    /// Decode a video frame at `scene_time_sec` using explicit `(start_sec, speed, loop_clip)`
    /// playback settings (with optional URI query overrides when defaults are passed).
    /// Returns `(decoded_rgba8, quantized_clip_frame_idx)`.
    pub fn load_video_frame(
        &mut self,
        src: &str,
        scene_time_sec: f64,
        start_sec: f64,
        speed: f64,
        loop_clip: bool,
    ) -> Result<(Arc<DecodedImage>, u64)> {
        let (path, spec) = self.resolve_video_path(src)?;
        let eff_start = if start_sec > 0.0 {
            start_sec
        } else {
            spec.start_sec.unwrap_or(0.0)
        };
        let eff_speed = if (speed - 1.0).abs() > 1e-6 {
            speed
        } else {
            spec.speed.unwrap_or(speed)
        };
        let eff_loop = spec.loop_clip.unwrap_or(loop_clip);
        self.video_cache
            .decode_frame_at_time(&path, scene_time_sec, eff_start, eff_speed, eff_loop)
    }

    /// Decode a video frame using URI query params (`?start=&speed=&loop=`) or defaults
    /// (`start=0.0, speed=1.0, loop=true`). Ideal for 3D `MaterialPbr.texture` video planes.
    pub fn load_video_frame_uri(
        &mut self,
        src: &str,
        scene_time_sec: f64,
    ) -> Result<(Arc<DecodedImage>, u64)> {
        let (path, spec) = self.resolve_video_path(src)?;
        let start = spec.start_sec.unwrap_or(0.0);
        let speed = spec.speed.unwrap_or(1.0);
        let loop_clip = spec.loop_clip.unwrap_or(true);
        self.video_cache
            .decode_frame_at_time(&path, scene_time_sec, start, speed, loop_clip)
    }

    /// Decode a video frame and optionally apply archival sepia grading.
    pub fn load_video_frame_sepia(
        &mut self,
        src: &str,
        scene_time_sec: f64,
        start_sec: f64,
        speed: f64,
        loop_clip: bool,
        sepia_amount: f32,
    ) -> Result<Arc<DecodedImage>> {
        let (frame_img, _) =
            self.load_video_frame(src, scene_time_sec, start_sec, speed, loop_clip)?;
        let amt = sepia_amount.clamp(0.0, 1.0);
        if amt <= 0.01 {
            return Ok(frame_img);
        }
        let graded = apply_sepia_rgba(&frame_img.rgba, amt);
        Ok(Arc::new(DecodedImage::from_rgba(
            frame_img.width,
            frame_img.height,
            graded,
        )?))
    }

    /// Load and cache a decoded RGBA8 image from `asset://`, `procedural://<kind>`, `.hdr`
    /// (Reinhard-tonemapped fallback), video frame 0, or disk.
    pub fn load_image(&mut self, src: &str) -> Result<Arc<DecodedImage>> {
        if is_video_uri(src) {
            let (img, _) = self.load_video_frame_uri(src, 0.0)?;
            return Ok(img);
        }
        if let Some(cached) = self.image_cache.get(src) {
            return Ok(Arc::clone(cached));
        }

        let decoded = if let Some(proc_spec) = src.strip_prefix("procedural://") {
            synthesize_procedural_texture(proc_spec)?
        } else {
            let bytes = self.load_bytes(src)?;
            if is_hdr_uri(src) || is_hdr_bytes(&bytes) {
                let hdr = DecodedHdrImage::from_hdr_bytes(&bytes)
                    .with_context(|| format!("Failed decoding Radiance HDR asset `{src}`"))?;
                hdr.to_tonemapped_rgba8()?
            } else {
                DecodedImage::from_encoded_bytes(&bytes)
                    .with_context(|| format!("Failed decoding image asset `{src}`"))?
            }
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

    /// Look up cached or newly decoded image/video dimensions `(width, height)`.
    pub fn image_dimensions(&mut self, src: &str) -> Option<(u32, u32)> {
        if is_video_uri(src) {
            return self.video_dimensions(src).ok();
        }
        if is_hdr_uri(src) {
            return self.load_hdr_image(src).ok().map(|h| (h.width, h.height));
        }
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
/// - `procedural://wood_desk` / `wood_desk_normal` / `wood_desk_mr` — weathered archival oiled wood workbench + PBR maps
/// - `procedural://topo_map` — vintage Italian topographic parchment map with contour lines
/// - `procedural://blueprint_grid` — vintage drafting vellum/cyanotype mechanical blueprint
/// - `procedural://steel_door_left` / `procedural://steel_door_right` — riveted weathered steel door with frosted wire window + red emblem
/// - `procedural://brushed_metal` / `brushed_metal_normal` / `brushed_metal_mr` — anisotropic brushed steel + PBR maps
/// - `procedural://radial_metal` / `radial_metal_normal` / `radial_metal_mr` — lathe-turned radial machined metal + PBR maps
/// - `procedural://asphalt` — dark reflective asphalt timeline floor
/// - `procedural://spark_streak` — tapered incandescent molten spark streak mask
/// - `procedural://hdri_workshop` / `hdri_daylight` / `hdri_noir` — equirectangular studio HDRI environment maps
pub fn synthesize_procedural_texture(kind: &str) -> Result<DecodedImage> {
    let name = kind.trim().to_ascii_lowercase();
    match name.as_str() {
        "window_grid" => gen_window_grid(512, 512),
        "wood_desk" => gen_wood_desk(512, 512),
        "wood_desk_normal" => gen_wood_desk_normal(512, 512),
        "wood_desk_mr" => gen_wood_desk_mr(512, 512),
        "topo_map" => gen_topo_map(512, 512),
        "blueprint_grid" | "blueprint" => gen_blueprint(512, 512),
        "steel_door_left" => gen_steel_door(512, 512, true),
        "steel_door_right" => gen_steel_door(512, 512, false),
        "brushed_metal" => gen_brushed_metal(512, 512),
        "brushed_metal_normal" => gen_brushed_metal_normal(512, 512),
        "brushed_metal_mr" => gen_brushed_metal_mr(512, 512),
        "radial_metal" => gen_radial_metal(512, 512),
        "radial_metal_normal" => gen_radial_metal_normal(512, 512),
        "radial_metal_mr" => gen_radial_metal_mr(512, 512),
        "asphalt" => gen_asphalt(512, 512),
        "spark_streak" => gen_spark_streak(128, 32),
        "hdri_workshop" => gen_hdri_env(512, 256, 0),
        "hdri_daylight" => gen_hdri_env(512, 256, 1),
        "hdri_noir" => gen_hdri_env(512, 256, 2),
        other => bail!(
            "Unknown procedural texture `procedural://{other}` (expected window_grid, wood_desk[_normal|_mr], topo_map, blueprint_grid, steel_door_left, steel_door_right, brushed_metal[_normal|_mr], radial_metal[_normal|_mr], asphalt, spark_streak, hdri_workshop, hdri_daylight, hdri_noir)"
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

#[inline]
fn height_to_normal_map(w: u32, h: u32, heights: &[f32], strength: f32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let ym = if y == 0 { h - 1 } else { y - 1 };
        let yp = if y + 1 == h { 0 } else { y + 1 };
        for x in 0..w {
            let xm = if x == 0 { w - 1 } else { x - 1 };
            let xp = if x + 1 == w { 0 } else { x + 1 };
            let hl = heights[(y * w + xm) as usize];
            let hr = heights[(y * w + xp) as usize];
            let hd = heights[(ym * w + x) as usize];
            let hu = heights[(yp * w + x) as usize];
            let dx = (hl - hr) * strength;
            let dy = (hd - hu) * strength;
            let dz = 1.0_f32;
            let inv = 1.0 / (dx * dx + dy * dy + dz * dz).sqrt();
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = ((dx * inv * 0.5 + 0.5) * 255.0).clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = ((dy * inv * 0.5 + 0.5) * 255.0).clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = ((dz * inv * 0.5 + 0.5) * 255.0).clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn wood_desk_height(u: f32, v: f32) -> (f32, bool) {
    let n = fbm(u * 4.0, v * 28.0);
    let rings = ((v * 38.0 + n * 6.5).sin() * 0.5 + 0.5).powf(0.7);
    let fine = fbm(u * 26.0, v * 90.0) * 0.16;
    let seam_f = (v * 5.0).fract();
    let seam = seam_f < 0.015;
    let h = if seam { 0.08 } else { 0.42 + rings * 0.42 + fine };
    (h, seam)
}

fn gen_wood_desk_normal(w: u32, h: u32) -> Result<DecodedImage> {
    let mut heights = vec![0.0_f32; (w * h) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            heights[(y * w + x) as usize] = wood_desk_height(u, v).0;
        }
    }
    height_to_normal_map(w, h, &heights, 2.4)
}

fn gen_wood_desk_mr(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let (ht, seam) = wood_desk_height(u, v);
            let oil_patch = fbm(u * 6.0 + 2.1, v * 6.0 + 4.3);
            let ao = if seam { 0.35 } else { (0.78 + ht * 0.22).clamp(0.4, 1.0) };
            let rough = if seam {
                0.92
            } else {
                (0.32 + (1.0 - ht) * 0.34 + oil_patch * 0.16).clamp(0.24, 0.88)
            };
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = (ao * 255.0) as u8;
            rgba[idx + 1] = (rough * 255.0) as u8;
            rgba[idx + 2] = 0; // dielectric oiled wood
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_brushed_metal_normal(w: u32, h: u32) -> Result<DecodedImage> {
    let mut heights = vec![0.0_f32; (w * h) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let streak = fbm(u * 4.0, v * 72.0);
            let micro = hash2(x / 3, y) * 0.18;
            heights[(y * w + x) as usize] = streak * 0.82 + micro;
        }
    }
    height_to_normal_map(w, h, &heights, 1.6)
}

fn gen_brushed_metal_mr(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let streak = fbm(u * 4.0, v * 64.0);
            let patina = fbm(u * 9.0 + 5.2, v * 9.0 + 1.3);
            let ao = (0.82 + streak * 0.18).clamp(0.5, 1.0);
            let rough = (0.20 + (1.0 - streak) * 0.24 + patina * 0.12).clamp(0.14, 0.62);
            let metal = (0.88 + streak * 0.10 - patina * 0.08).clamp(0.70, 0.98);
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = (ao * 255.0) as u8;
            rgba[idx + 1] = (rough * 255.0) as u8;
            rgba[idx + 2] = (metal * 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

#[inline]
fn radial_metal_sample(u: f32, v: f32) -> (f32, f32, f32) {
    let dx = (u - 0.5) * 2.0;
    let dy = (v - 0.5) * 2.0;
    let r = (dx * dx + dy * dy).sqrt();
    let ang = dy.atan2(dx);
    let grooves = (r * 135.0).sin() * 0.5 + 0.5;
    let micro_grooves = (r * 340.0 + fbm(dx * 5.0 + 2.0, dy * 5.0 + 3.0) * 2.5).sin() * 0.5 + 0.5;
    let aniso = (ang * 2.0).cos().abs() * 0.22 + (ang * 6.0).sin() * 0.06;
    let wear = fbm(dx * 6.5 + 1.1, dy * 6.5 + 4.7);
    let groove_band = if (r - 0.88).abs() < 0.025 || (r - 0.44).abs() < 0.02 {
        0.35
    } else {
        1.0
    };
    let h = (0.35 + grooves * 0.32 + micro_grooves * 0.23 + wear * 0.10) * groove_band;
    (h, aniso, wear)
}

fn gen_radial_metal(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let (ht, aniso, wear) = radial_metal_sample(u, v);
            let base = (132.0 + ht * 78.0 + aniso * 46.0 - wear * 28.0).clamp(55.0, 245.0);
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = (base * 1.03).clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = (base * 0.99).clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = (base * 0.92).clamp(0.0, 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

fn gen_radial_metal_normal(w: u32, h: u32) -> Result<DecodedImage> {
    let mut heights = vec![0.0_f32; (w * h) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            heights[(y * w + x) as usize] = radial_metal_sample(u, v).0;
        }
    }
    height_to_normal_map(w, h, &heights, 2.8)
}

fn gen_radial_metal_mr(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = y as f32 / h as f32;
        for x in 0..w {
            let u = x as f32 / w as f32;
            let (ht, _aniso, wear) = radial_metal_sample(u, v);
            let ao = (0.58 + ht * 0.42).clamp(0.35, 1.0);
            let rough = (0.16 + (1.0 - ht) * 0.26 + wear * 0.16).clamp(0.12, 0.58);
            let metal = (0.94 - wear * 0.14).clamp(0.72, 0.98);
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = (ao * 255.0) as u8;
            rgba[idx + 1] = (rough * 255.0) as u8;
            rgba[idx + 2] = (metal * 255.0) as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

/// Smooth incandescent molten spark streak mask: white-hot core near u=0.82, feathered amber tail toward u=0.
fn gen_spark_streak(w: u32, h: u32) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = (y as f32 + 0.5) / h as f32;
        let dy = (v - 0.5) * 2.0;
        for x in 0..w {
            let u = (x as f32 + 0.5) / w as f32;
            let width_profile = (0.35 + 0.65 * u.powf(0.6))
                * (1.0 - ((u - 0.84) / 0.18).max(0.0).powi(2)).max(0.0);
            let cross = (-(dy * dy) / (2.0 * (0.28 * width_profile.max(0.05)).powi(2))).exp();
            let head_glow = (-((u - 0.82) * 5.2).powi(2)).exp();
            let tail_fade = u.powf(1.35) * (1.0 - ((u - 0.88) / 0.12).clamp(0.0, 1.0));
            let alpha = (cross * (tail_fade * 0.78 + head_glow * 0.95)).clamp(0.0, 1.0);
            let core = (head_glow * cross).clamp(0.0, 1.0);
            let r = (255.0 * (0.85 + 0.15 * core)).clamp(0.0, 255.0) as u8;
            let g = (255.0 * (0.34 + 0.62 * core + 0.15 * u)).clamp(0.0, 255.0) as u8;
            let b = (255.0 * (0.06 + 0.78 * core * core)).clamp(0.0, 255.0) as u8;
            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = r;
            rgba[idx + 1] = g;
            rgba[idx + 2] = b;
            rgba[idx + 3] = (alpha * 255.0).round() as u8;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

/// Equirectangular procedural cinema HDRI studio map (`preset`: 0=workshop, 1=daylight, 2=noir).
fn gen_hdri_env(w: u32, h: u32, preset: u8) -> Result<DecodedImage> {
    let mut rgba = vec![0u8; (w * h * 4) as usize];
    for y in 0..h {
        let v = (y as f32 + 0.5) / h as f32;
        let theta = v * std::f32::consts::PI;
        let sin_t = theta.sin();
        let dy = theta.cos();
        for x in 0..w {
            let u = (x as f32 + 0.5) / w as f32;
            let phi = (u - 0.5) * std::f32::consts::TAU;
            let dx = sin_t * phi.cos();
            let dz = sin_t * phi.sin();

            let up = (dy * 0.5 + 0.5).clamp(0.0, 1.0);
            let (mut r, mut g, mut b) = match preset {
                1 => {
                    let sky_lo = [0.46_f32, 0.58, 0.72];
                    let sky_hi = [0.22_f32, 0.42, 0.76];
                    let gnd = [0.16_f32, 0.13, 0.11];
                    let mix_up = ((dy + 0.08) / 0.25).clamp(0.0, 1.0);
                    let sky_t = dy.clamp(0.0, 1.0).powf(0.6);
                    let sr = sky_lo[0] + (sky_hi[0] - sky_lo[0]) * sky_t;
                    let sg = sky_lo[1] + (sky_hi[1] - sky_lo[1]) * sky_t;
                    let sb = sky_lo[2] + (sky_hi[2] - sky_lo[2]) * sky_t;
                    (
                        gnd[0] + (sr - gnd[0]) * mix_up,
                        gnd[1] + (sg - gnd[1]) * mix_up,
                        gnd[2] + (sb - gnd[2]) * mix_up,
                    )
                }
                2 => {
                    let base = 0.04 + 0.11 * up * up;
                    (base, base * 1.02, base * 1.08)
                }
                _ => {
                    let floor = [0.06_f32, 0.04, 0.03];
                    let wall = [0.14_f32, 0.11, 0.095];
                    let ceil = [0.22_f32, 0.18, 0.14];
                    if up < 0.48 {
                        let t = up / 0.48;
                        (
                            floor[0] + (wall[0] - floor[0]) * t,
                            floor[1] + (wall[1] - floor[1]) * t,
                            floor[2] + (wall[2] - floor[2]) * t,
                        )
                    } else {
                        let t = (up - 0.48) / 0.52;
                        (
                            wall[0] + (ceil[0] - wall[0]) * t,
                            wall[1] + (ceil[1] - wall[1]) * t,
                            wall[2] + (ceil[2] - wall[2]) * t,
                        )
                    }
                }
            };

            let add_lobe = |r: &mut f32,
                            g: &mut f32,
                            b: &mut f32,
                            lx: f32,
                            ly: f32,
                            lz: f32,
                            pwr: f32,
                            col: [f32; 3]| {
                let len = (lx * lx + ly * ly + lz * lz).sqrt().max(1e-5);
                let d = ((dx * lx + dy * ly + dz * lz) / len).max(0.0).powf(pwr);
                *r += col[0] * d;
                *g += col[1] * d;
                *b += col[2] * d;
            };

            match preset {
                1 => {
                    add_lobe(&mut r, &mut g, &mut b, 0.55, 0.68, 0.48, 38.0, [1.2, 1.05, 0.85]);
                    add_lobe(&mut r, &mut g, &mut b, -0.65, 0.42, -0.55, 8.0, [0.42, 0.55, 0.72]);
                }
                2 => {
                    add_lobe(&mut r, &mut g, &mut b, 0.65, 0.55, 0.42, 26.0, [1.05, 1.05, 1.08]);
                    add_lobe(&mut r, &mut g, &mut b, -0.78, 0.25, -0.52, 18.0, [0.75, 0.82, 0.94]);
                }
                _ => {
                    add_lobe(&mut r, &mut g, &mut b, 0.48, 0.76, 0.44, 18.0, [1.15, 0.84, 0.48]);
                    let pane_grid = if ((u * 18.0).fract() > 0.12) && ((v * 10.0).fract() > 0.14) {
                        1.0
                    } else {
                        0.15
                    };
                    add_lobe(
                        &mut r,
                        &mut g,
                        &mut b,
                        -0.72,
                        0.36,
                        -0.58,
                        12.0,
                        [0.44 * pane_grid, 0.64 * pane_grid, 0.96 * pane_grid],
                    );
                    let strip = (-((dy - 0.08).abs() * 14.0)).exp() * (dz + 0.3).clamp(0.0, 1.0);
                    r += 0.38 * strip;
                    g += 0.28 * strip;
                    b += 0.18 * strip;
                }
            }

            let idx = ((y * w + x) * 4) as usize;
            rgba[idx] = (r.clamp(0.0, 1.0).powf(1.0 / 2.2) * 255.0).round() as u8;
            rgba[idx + 1] = (g.clamp(0.0, 1.0).powf(1.0 / 2.2) * 255.0).round() as u8;
            rgba[idx + 2] = (b.clamp(0.0, 1.0).powf(1.0 / 2.2) * 255.0).round() as u8;
            rgba[idx + 3] = 255;
        }
    }
    DecodedImage::from_rgba(w, h, rgba)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn f16_to_f32_test(bits: u16) -> f32 {
        let sign = ((bits & 0x8000) as u32) << 16;
        let exp = ((bits >> 10) & 0x1F) as i32;
        let mant = (bits & 0x03FF) as u32;
        if exp == 0 {
            if mant == 0 {
                return f32::from_bits(sign);
            }
            let val = (mant as f32) * 2.0_f32.powi(-24);
            return if sign != 0 { -val } else { val };
        }
        let f_exp = ((exp - 15 + 127) as u32) << 23;
        f32::from_bits(sign | f_exp | (mant << 13))
    }

    #[test]
    fn radiance_hdr_uncompressed_preserves_hdr_highlights_above_one() {
        // Minimal valid 2x2 uncompressed `#?RADIANCE` file:
        // Pixel (0,0): [255, 128, 0, 132] -> scale = 2^(132-136) = 1/16 -> (15.9375, 8.0, 0.0)
        // Pixel (1,0): [128, 128, 128, 129] -> scale = 2^(-7) = 1/128 -> (1.0, 1.0, 1.0)
        // Pixel (0,1): [0, 0, 0, 0] -> exact black (0.0, 0.0, 0.0)
        // Pixel (1,1): [128, 64, 32, 135] -> scale = 2^(-1) = 0.5 -> (64.0, 32.0, 16.0)
        let mut bytes = b"#?RADIANCE\n# test hdr\nFORMAT=32-bit_rle_rgbe\n\n-Y 2 +X 2\n".to_vec();
        bytes.extend_from_slice(&[
            255, 128, 0, 132, // (0,0) HDR sun highlight > 1.0
            128, 128, 128, 129, // (1,0) unit white
            0, 0, 0, 0, // (0,1) zero radiance
            128, 64, 32, 135, // (1,1) ultra-bright 64.0 radiance
        ]);

        assert!(is_hdr_bytes(&bytes));
        assert!(is_hdr_uri("studio_4k.HDR"));
        assert!(!is_hdr_uri("studio_4k.png"));

        let hdr = DecodedHdrImage::from_hdr_bytes(&bytes).expect("decode uncompressed .hdr");
        assert_eq!((hdr.width, hdr.height), (2, 2));
        assert_eq!(hdr.rgba_f32.len(), 16);

        // Pixel (0,0)
        assert!((hdr.rgba_f32[0] - 15.9375).abs() < 1e-4);
        assert!((hdr.rgba_f32[1] - 8.0).abs() < 1e-4);
        assert_eq!(hdr.rgba_f32[2], 0.0);
        assert_eq!(hdr.rgba_f32[3], 1.0);

        // Pixel (1,0)
        assert!((hdr.rgba_f32[4] - 1.0).abs() < 1e-5);
        assert!((hdr.rgba_f32[5] - 1.0).abs() < 1e-5);
        assert!((hdr.rgba_f32[6] - 1.0).abs() < 1e-5);

        // Pixel (0,1)
        assert_eq!(&hdr.rgba_f32[8..12], &[0.0, 0.0, 0.0, 1.0]);

        // Pixel (1,1): true HDR radiance > 1.0
        assert!((hdr.rgba_f32[12] - 64.0).abs() < 1e-4);
        assert!((hdr.rgba_f32[13] - 32.0).abs() < 1e-4);
        assert!((hdr.rgba_f32[14] - 16.0).abs() < 1e-4);

        // Verify Rgba16Float packing preserves HDR values > 1.0 cleanly
        let f16_bytes = hdr.to_rgba16f_bytes();
        assert_eq!(f16_bytes.len(), 2 * 2 * 8);
        let p00_r = f16_to_f32_test(u16::from_le_bytes([f16_bytes[0], f16_bytes[1]]));
        let p11_r = f16_to_f32_test(u16::from_le_bytes([f16_bytes[24], f16_bytes[25]]));
        assert!((p00_r - 15.9375).abs() < 0.05, "got f16 r={p00_r}");
        assert!((p11_r - 64.0).abs() < 0.1, "got f16 r={p11_r}");
    }

    #[test]
    fn radiance_hdr_adaptive_rle_decodes_cleanly() {
        // Minimal 8x2 `#?RGBE` new-style adaptive RLE image (width=8 triggers new RLE header [2,2,0,8])
        let mut bytes = b"#?RGBE\nFORMAT=32-bit_rle_rgbe\n\n-Y 2 +X 8\n".to_vec();

        // Row 0: RLE run of 8 identical HDR pixels [200, 100, 50, 134] -> scale = 2^(-2) = 0.25 -> (50.0, 25.0, 12.5)
        bytes.extend_from_slice(&[2, 2, 0, 8]);
        bytes.extend_from_slice(&[128 + 8, 200]); // R plane: run of 8 * 200
        bytes.extend_from_slice(&[128 + 8, 100]); // G plane: run of 8 * 100
        bytes.extend_from_slice(&[128 + 8, 50]); // B plane: run of 8 * 50
        bytes.extend_from_slice(&[128 + 8, 134]); // E plane: run of 8 * 134

        // Row 1: literal run of 8 pixels with increasing R and constant G=0, B=0, E=130 (scale=2^-6=1/64)
        bytes.extend_from_slice(&[2, 2, 0, 8]);
        bytes.extend_from_slice(&[8, 64, 128, 192, 255, 64, 128, 192, 255]); // R literal 8
        bytes.extend_from_slice(&[128 + 8, 0]); // G run 8 * 0
        bytes.extend_from_slice(&[128 + 8, 0]); // B run 8 * 0
        bytes.extend_from_slice(&[128 + 8, 130]); // E run 8 * 130

        let hdr = DecodedHdrImage::from_hdr_bytes(&bytes).expect("decode adaptive RLE .hdr");
        assert_eq!((hdr.width, hdr.height), (8, 2));

        // Check row 0 (all 8 pixels == 50.0, 25.0, 12.5)
        for x in 0..8 {
            let idx = x * 4;
            assert!((hdr.rgba_f32[idx] - 50.0).abs() < 1e-4);
            assert!((hdr.rgba_f32[idx + 1] - 25.0).abs() < 1e-4);
            assert!((hdr.rgba_f32[idx + 2] - 12.5).abs() < 1e-4);
        }
        // Check row 1 pixel 3: 255 / 64 = 3.984375 > 1.0
        let r1p3 = (8 + 3) * 4;
        assert!((hdr.rgba_f32[r1p3] - (255.0 / 64.0)).abs() < 1e-4);
        assert_eq!(hdr.rgba_f32[r1p3 + 1], 0.0);

        // Verify AssetLibrary loads embedded `asset://` .hdr even when `allow_external_fs == false`
        let mut embedded = BTreeMap::new();
        embedded.insert("studio_env".to_string(), bytes);
        let mut untrusted = AssetLibrary::new(embedded, None, false);
        let loaded = untrusted
            .try_load_hdr_image("asset://studio_env")
            .expect("embedded hdr lookup")
            .expect("detected via #?RGBE magic");
        assert_eq!((loaded.width, loaded.height), (8, 2));
        assert!((loaded.rgba_f32[0] - 50.0).abs() < 1e-4);

        // Fail-closed: untrusted library must refuse external .hdr and external .mp4 / video://
        assert!(untrusted.load_hdr_image("/etc/hosts").is_err());
        assert!(untrusted.load_video_frame_uri("/var/tmp/clip.mp4", 0.0).is_err());
        assert!(untrusted.load_video_frame_uri("video:///var/tmp/clip.mp4", 0.0).is_err());
    }
}
