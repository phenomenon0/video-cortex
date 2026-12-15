//! FFmpeg-backed MP4/MOV/WebM/MKV video-clip B-roll frame decoder with `ffprobe`
//! metadata probing, bounded-resolution streaming decode, and an LRU RGBA8 frame cache.
//!
//! Supports both 2D Vello (`NodeKind::Image`) and 3D `wgpu` (`CinemaGpuPipeline`) dynamic
//! video textures while respecting `AssetLibrary.allow_external_fs` (fail-closed for
//! untrusted Cowrie bundles).

use crate::assets::DecodedImage;
use anyhow::{Context, Result, bail};
use serde::Deserialize;
use std::collections::HashMap;
use std::fmt;
use std::io::{BufReader, Read};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdout, Command, Stdio};
use std::sync::Arc;

/// Explicit URI prefix for video B-roll assets (`video://path/to/clip.mp4?start=1.5&speed=1.0&loop=true`).
pub const VIDEO_URI_PREFIX: &str = "video://";

/// Hard upper bound on decoded video frame width/height so GPU and RAM stay bounded.
pub const DEFAULT_MAX_VIDEO_DIM: u32 = 1920;

/// Default maximum number of decoded RGBA8 frames kept resident in the LRU cache.
pub const DEFAULT_MAX_CACHE_FRAMES: usize = 48;

/// Default maximum byte budget for cached RGBA8 video frames (192 MiB).
pub const DEFAULT_MAX_CACHE_BYTES: usize = 192 * 1024 * 1024;

/// Maximum number of concurrent open FFmpeg streaming decoder subprocesses.
const MAX_OPEN_STREAMS: usize = 4;

/// If seeking forward within this many frames on an already-open stream, advance in-place
/// instead of respawning `ffmpeg`.
const MAX_FORWARD_SKIP_FRAMES: u64 = 16;

/// When no stream is open and the requested frame is near the start of the clip, decode from
/// frame 0 so frame indexing is 100% exact regardless of container GOP alignment.
const EXACT_START_THRESHOLD_FRAMES: u64 = 24;

/// Parsed video URI including optional inline playback overrides (`?start=&speed=&loop=`).
#[derive(Debug, Clone, PartialEq)]
pub struct VideoUriSpec {
    /// Underlying asset URI (`asset://...`) or filesystem path (stripped of `video://` and query).
    pub path: String,
    pub start_sec: Option<f64>,
    pub speed: Option<f64>,
    pub loop_clip: Option<bool>,
}

/// Strip optional `?query` or `#fragment` suffix from an asset URI for extension inspection.
fn strip_uri_suffix(raw: &str) -> &str {
    let no_frag = raw.split('#').next().unwrap_or(raw);
    if let Some((before, query)) = no_frag.split_once('?')
        && query.contains('=')
    {
        return before;
    }
    no_frag
}

/// Returns `true` if `src` refers to a video clip via `video://` prefix or `.mp4`/`.mov`/`.webm`/`.mkv` extension.
pub fn is_video_uri(src: &str) -> bool {
    let trimmed = src.trim();
    if trimmed.is_empty() || trimmed.starts_with("procedural://") {
        return false;
    }
    if trimmed.len() >= VIDEO_URI_PREFIX.len()
        && trimmed[..VIDEO_URI_PREFIX.len()].eq_ignore_ascii_case(VIDEO_URI_PREFIX)
    {
        return true;
    }
    let clean = strip_uri_suffix(trimmed);
    let ext = Path::new(clean)
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_ascii_lowercase());
    matches!(
        ext.as_deref(),
        Some("mp4" | "mov" | "webm" | "mkv")
    )
}

/// Parse a video URI (`video://...`, `asset://clip.mp4`, or `/path/to/clip.mp4?start=1.5&speed=0.5&loop=false`).
pub fn parse_video_uri(src: &str) -> VideoUriSpec {
    let trimmed = src.trim();
    let without_scheme = if trimmed.len() >= VIDEO_URI_PREFIX.len()
        && trimmed[..VIDEO_URI_PREFIX.len()].eq_ignore_ascii_case(VIDEO_URI_PREFIX)
    {
        &trimmed[VIDEO_URI_PREFIX.len()..]
    } else {
        trimmed
    };

    let without_frag = without_scheme.split('#').next().unwrap_or(without_scheme);
    let (path_part, query_opt) = match without_frag.split_once('?') {
        Some((p, q)) if q.contains('=') => (p, Some(q)),
        _ => (without_frag, None),
    };

    let mut spec = VideoUriSpec {
        path: path_part.to_string(),
        start_sec: None,
        speed: None,
        loop_clip: None,
    };

    if let Some(query) = query_opt {
        for pair in query.split('&') {
            let Some((k, v)) = pair.split_once('=') else {
                continue;
            };
            let key = k.trim().to_ascii_lowercase();
            let val = v.trim();
            match key.as_str() {
                "start" | "start_sec" | "video_start_sec" => {
                    if let Ok(n) = val.parse::<f64>()
                        && n.is_finite()
                        && n >= 0.0
                    {
                        spec.start_sec = Some(n);
                    }
                }
                "speed" | "video_speed" => {
                    if let Ok(n) = val.parse::<f64>()
                        && n.is_finite()
                        && n >= 0.0
                    {
                        spec.speed = Some(n);
                    }
                }
                "loop" | "video_loop" => {
                    let lc = val.to_ascii_lowercase();
                    if matches!(lc.as_str(), "1" | "true" | "yes" | "on") {
                        spec.loop_clip = Some(true);
                    } else if matches!(lc.as_str(), "0" | "false" | "no" | "off") {
                        spec.loop_clip = Some(false);
                    }
                }
                _ => {}
            }
        }
    }

    spec
}

/// Compute bounded output dimensions capped at `max_dim` while preserving aspect ratio
/// and rounding scaled outputs to even pixel dimensions (`>= 2`).
pub fn clamp_video_dimensions(src_w: u32, src_h: u32, max_dim: u32) -> (u32, u32) {
    let cap = max_dim.clamp(16, DEFAULT_MAX_VIDEO_DIM);
    if src_w == 0 || src_h == 0 {
        return (2, 2);
    }
    if src_w <= cap && src_h <= cap {
        return (src_w, src_h);
    }
    let scale = (cap as f64) / (src_w.max(src_h) as f64);
    let mut ow = ((src_w as f64 * scale).round() as u32).clamp(2, cap);
    let mut oh = ((src_h as f64 * scale).round() as u32).clamp(2, cap);
    if ow > 2 {
        ow &= !1;
    }
    if oh > 2 {
        oh &= !1;
    }
    (ow.max(2), oh.max(2))
}

/// Probed video stream metadata returned by `ffprobe`.
#[derive(Debug, Clone)]
pub struct VideoClipMeta {
    pub path: PathBuf,
    pub src_width: u32,
    pub src_height: u32,
    pub out_width: u32,
    pub out_height: u32,
    pub fps: f64,
    pub duration_sec: f64,
}

impl VideoClipMeta {
    /// Total frame count estimate based on `duration_sec * fps` (at least 1 when duration > 0).
    pub fn total_frames_estimate(&self) -> Option<u64> {
        if self.duration_sec > 1e-4 && self.fps > 1e-4 {
            Some(((self.duration_sec * self.fps).floor() as u64).max(1))
        } else {
            None
        }
    }
}

/// Diagnostic counters for [`VideoClipCache`].
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct VideoCacheStats {
    pub cached_frames: usize,
    pub cached_bytes: usize,
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
}

#[derive(Debug, Deserialize)]
struct FfprobeOutput {
    #[serde(default)]
    streams: Vec<FfprobeStream>,
    #[serde(default)]
    format: Option<FfprobeFormat>,
}

#[derive(Debug, Deserialize)]
struct FfprobeStream {
    #[serde(default)]
    width: Option<u32>,
    #[serde(default)]
    height: Option<u32>,
    #[serde(default)]
    r_frame_rate: Option<String>,
    #[serde(default)]
    avg_frame_rate: Option<String>,
    #[serde(default)]
    duration: Option<String>,
}

#[derive(Debug, Deserialize)]
struct FfprobeFormat {
    #[serde(default)]
    duration: Option<String>,
}

fn parse_ffprobe_rate(raw: Option<&str>) -> Option<f64> {
    let s = raw?.trim();
    if s.is_empty() || s == "0/0" {
        return None;
    }
    let val = if let Some((num_s, den_s)) = s.split_once('/') {
        let num = num_s.trim().parse::<f64>().ok()?;
        let den = den_s.trim().parse::<f64>().ok()?;
        if den.abs() < 1e-9 {
            return None;
        }
        num / den
    } else {
        s.parse::<f64>().ok()?
    };
    if val.is_finite() && val > 0.1 && val <= 480.0 {
        Some(val)
    } else {
        None
    }
}

fn parse_ffprobe_duration(raw: Option<&str>) -> Option<f64> {
    let val = raw?.trim().parse::<f64>().ok()?;
    if val.is_finite() && val > 0.0 {
        Some(val)
    } else {
        None
    }
}

#[derive(Debug, Clone, Hash, PartialEq, Eq)]
struct FrameCacheKey {
    path: PathBuf,
    frame_idx: u64,
}

#[derive(Debug, Clone)]
struct CachedFrame {
    image: Arc<DecodedImage>,
    bytes: usize,
    last_used_tick: u64,
}

struct StreamingDecoder {
    child: Child,
    stdout: BufReader<ChildStdout>,
    next_frame_idx: u64,
    width: u32,
    height: u32,
    last_used_tick: u64,
}

impl StreamingDecoder {
    fn spawn(meta: &VideoClipMeta, start_frame: u64, tick: u64) -> Result<Self> {
        let mut cmd = Command::new("ffmpeg");
        cmd.arg("-nostdin").arg("-v").arg("error");

        if start_frame > 0 {
            let seek_sec = (start_frame as f64) / meta.fps.max(1.0);
            cmd.arg("-ss").arg(format!("{seek_sec:.6}"));
        }

        cmd.arg("-i")
            .arg(&meta.path)
            .arg("-an")
            .arg("-sn")
            .arg("-dn");

        if meta.out_width != meta.src_width || meta.out_height != meta.src_height {
            cmd.arg("-vf")
                .arg(format!("scale={}:{}:flags=bilinear", meta.out_width, meta.out_height));
        }

        cmd.arg("-f")
            .arg("rawvideo")
            .arg("-pix_fmt")
            .arg("rgba")
            .arg("pipe:1")
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null());

        let mut child = cmd.spawn().with_context(|| {
            format!(
                "Failed spawning `ffmpeg` video decoder for {}",
                meta.path.display()
            )
        })?;

        let stdout = child
            .stdout
            .take()
            .context("FFmpeg decoder child stdout was not piped")?;

        let frame_bytes = (meta.out_width as usize)
            .saturating_mul(meta.out_height as usize)
            .saturating_mul(4);
        let buf_cap = frame_bytes.clamp(64 * 1024, 4 * 1024 * 1024);

        Ok(Self {
            child,
            stdout: BufReader::with_capacity(buf_cap, stdout),
            next_frame_idx: start_frame,
            width: meta.out_width,
            height: meta.out_height,
            last_used_tick: tick,
        })
    }

    /// Read the next tightly-packed RGBA8 frame from stdout. Returns `Ok(None)` on clean EOF.
    fn read_next_frame(&mut self) -> Result<Option<DecodedImage>> {
        let frame_bytes = (self.width as usize)
            .checked_mul(self.height as usize)
            .and_then(|n| n.checked_mul(4))
            .context("Video frame dimensions overflowed RGBA buffer size")?;
        let mut buf = vec![0u8; frame_bytes];
        let mut filled = 0usize;
        while filled < frame_bytes {
            let n = self.stdout.read(&mut buf[filled..])?;
            if n == 0 {
                return Ok(None);
            }
            filled += n;
        }
        self.next_frame_idx = self.next_frame_idx.saturating_add(1);
        let decoded = DecodedImage::from_rgba(self.width, self.height, buf)?;
        Ok(Some(decoded))
    }
}

impl Drop for StreamingDecoder {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

/// FFmpeg-backed video clip frame cache with `ffprobe` metadata cache, active streaming
/// decoders for fast sequential playback, and a memory-bounded LRU frame cache.
pub struct VideoClipCache {
    max_dim: u32,
    max_cached_frames: usize,
    max_cache_bytes: usize,
    meta_cache: HashMap<PathBuf, VideoClipMeta>,
    frame_cache: HashMap<FrameCacheKey, CachedFrame>,
    streams: HashMap<PathBuf, StreamingDecoder>,
    current_bytes: usize,
    tick: u64,
    hits: u64,
    misses: u64,
    evictions: u64,
}

impl Default for VideoClipCache {
    fn default() -> Self {
        Self::new(
            DEFAULT_MAX_VIDEO_DIM,
            DEFAULT_MAX_CACHE_FRAMES,
            DEFAULT_MAX_CACHE_BYTES,
        )
    }
}

impl fmt::Debug for VideoClipCache {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("VideoClipCache")
            .field("max_dim", &self.max_dim)
            .field("cached_frames", &self.frame_cache.len())
            .field("cached_bytes", &self.current_bytes)
            .field("open_streams", &self.streams.len())
            .field("hits", &self.hits)
            .field("misses", &self.misses)
            .finish()
    }
}

impl Clone for VideoClipCache {
    fn clone(&self) -> Self {
        Self {
            max_dim: self.max_dim,
            max_cached_frames: self.max_cached_frames,
            max_cache_bytes: self.max_cache_bytes,
            meta_cache: self.meta_cache.clone(),
            frame_cache: self.frame_cache.clone(),
            // Active OS child processes are not shared across clones; re-opened lazily on demand.
            streams: HashMap::new(),
            current_bytes: self.current_bytes,
            tick: self.tick,
            hits: self.hits,
            misses: self.misses,
            evictions: self.evictions,
        }
    }
}

impl VideoClipCache {
    pub fn new(max_dim: u32, max_cached_frames: usize, max_cache_bytes: usize) -> Self {
        Self {
            max_dim: max_dim.clamp(16, DEFAULT_MAX_VIDEO_DIM),
            max_cached_frames: max_cached_frames.max(2),
            max_cache_bytes: max_cache_bytes.max(1024 * 1024),
            meta_cache: HashMap::new(),
            frame_cache: HashMap::new(),
            streams: HashMap::new(),
            current_bytes: 0,
            tick: 0,
            hits: 0,
            misses: 0,
            evictions: 0,
        }
    }

    pub fn stats(&self) -> VideoCacheStats {
        VideoCacheStats {
            cached_frames: self.frame_cache.len(),
            cached_bytes: self.current_bytes,
            hits: self.hits,
            misses: self.misses,
            evictions: self.evictions,
        }
    }

    pub fn clear(&mut self) {
        self.streams.clear();
        self.frame_cache.clear();
        self.meta_cache.clear();
        self.current_bytes = 0;
    }

    fn next_tick(&mut self) -> u64 {
        self.tick = self.tick.wrapping_add(1);
        self.tick
    }

    /// Probe native resolution, framerate, and duration via `ffprobe` (cached per clip path).
    pub fn probe_path(&mut self, path: &Path) -> Result<VideoClipMeta> {
        let key = path.to_path_buf();
        if let Some(meta) = self.meta_cache.get(&key) {
            return Ok(meta.clone());
        }

        if !path.is_file() {
            bail!("Video clip file not found: {}", path.display());
        }

        let output = Command::new("ffprobe")
            .arg("-v")
            .arg("error")
            .arg("-select_streams")
            .arg("v:0")
            .arg("-show_entries")
            .arg("stream=width,height,r_frame_rate,avg_frame_rate,duration")
            .arg("-show_entries")
            .arg("format=duration")
            .arg("-of")
            .arg("json")
            .arg(path)
            .stdin(Stdio::null())
            .output()
            .with_context(|| format!("Failed executing `ffprobe` on {}", path.display()))?;

        if !output.status.success() {
            let err_msg = String::from_utf8_lossy(&output.stderr);
            bail!(
                "`ffprobe` failed on {} (status {}): {}",
                path.display(),
                output.status,
                err_msg.trim()
            );
        }

        let parsed: FfprobeOutput = serde_json::from_slice(&output.stdout).with_context(|| {
            format!("Failed parsing `ffprobe` JSON for {}", path.display())
        })?;

        let stream = parsed
            .streams
            .into_iter()
            .next()
            .with_context(|| format!("No video stream found in {}", path.display()))?;

        let src_width = stream
            .width
            .filter(|&w| w > 0)
            .with_context(|| format!("Missing video width in {}", path.display()))?;
        let src_height = stream
            .height
            .filter(|&h| h > 0)
            .with_context(|| format!("Missing video height in {}", path.display()))?;

        let fps = parse_ffprobe_rate(stream.avg_frame_rate.as_deref())
            .or_else(|| parse_ffprobe_rate(stream.r_frame_rate.as_deref()))
            .unwrap_or(30.0);

        let duration_sec = parse_ffprobe_duration(stream.duration.as_deref())
            .or_else(|| {
                parsed
                    .format
                    .as_ref()
                    .and_then(|f| parse_ffprobe_duration(f.duration.as_deref()))
            })
            .unwrap_or(0.0);

        let (out_width, out_height) = clamp_video_dimensions(src_width, src_height, self.max_dim);
        let meta = VideoClipMeta {
            path: key.clone(),
            src_width,
            src_height,
            out_width,
            out_height,
            fps,
            duration_sec,
        };
        self.meta_cache.insert(key, meta.clone());
        Ok(meta)
    }

    /// Map a scene timestamp + playback parameters (`start_sec`, `speed`, `loop_clip`) to a
    /// quantized source clip frame index.
    pub fn compute_frame_index(
        meta: &VideoClipMeta,
        scene_time_sec: f64,
        start_sec: f64,
        speed: f64,
        loop_clip: bool,
    ) -> u64 {
        let fps = meta.fps.max(1.0);
        let safe_scene_t = if scene_time_sec.is_finite() {
            scene_time_sec.max(0.0)
        } else {
            0.0
        };
        let safe_start = if start_sec.is_finite() {
            start_sec.max(0.0)
        } else {
            0.0
        };
        let safe_speed = if speed.is_finite() && speed >= 0.0 {
            speed
        } else {
            1.0
        };

        let raw_t = safe_start + safe_scene_t * safe_speed;
        let clip_t = if meta.duration_sec > 1e-4 {
            if loop_clip {
                raw_t.rem_euclid(meta.duration_sec)
            } else {
                let last_t = (meta.duration_sec - 1.0 / fps).max(0.0);
                raw_t.min(last_t)
            }
        } else {
            raw_t.max(0.0)
        };

        let mut idx = (clip_t * fps + 1e-6).floor().max(0.0) as u64;
        if let Some(total) = meta.total_frames_estimate() {
            idx = idx.min(total.saturating_sub(1));
        }
        idx
    }

    fn insert_cached_frame(&mut self, path: &Path, frame_idx: u64, img: Arc<DecodedImage>) {
        let bytes = img.rgba.len();
        let tick = self.next_tick();
        let key = FrameCacheKey {
            path: path.to_path_buf(),
            frame_idx,
        };
        if let Some(prev) = self.frame_cache.insert(
            key,
            CachedFrame {
                image: img,
                bytes,
                last_used_tick: tick,
            },
        ) {
            self.current_bytes = self.current_bytes.saturating_sub(prev.bytes);
        }
        self.current_bytes = self.current_bytes.saturating_add(bytes);
        self.evict_lru_if_needed();
    }

    fn evict_lru_if_needed(&mut self) {
        while self.frame_cache.len() > self.max_cached_frames
            || (self.current_bytes > self.max_cache_bytes && self.frame_cache.len() > 1)
        {
            let oldest_key = self
                .frame_cache
                .iter()
                .min_by_key(|(_, v)| v.last_used_tick)
                .map(|(k, _)| k.clone());
            let Some(k) = oldest_key else {
                break;
            };
            if let Some(removed) = self.frame_cache.remove(&k) {
                self.current_bytes = self.current_bytes.saturating_sub(removed.bytes);
                self.evictions += 1;
            }
        }
    }

    fn evict_stream_if_full(&mut self, keep_path: &Path) {
        while self.streams.len() >= MAX_OPEN_STREAMS {
            let victim = self
                .streams
                .iter()
                .filter(|(k, _)| k.as_path() != keep_path)
                .min_by_key(|(_, s)| s.last_used_tick)
                .map(|(k, _)| k.clone());
            match victim {
                Some(k) => {
                    self.streams.remove(&k);
                }
                None => break,
            }
        }
    }

    /// Decode (or fetch from LRU cache) a specific `frame_index` of `path` as RGBA8.
    pub fn decode_frame(&mut self, path: &Path, frame_index: u64) -> Result<Arc<DecodedImage>> {
        let meta = self.probe_path(path)?;
        let target_frame = match meta.total_frames_estimate() {
            Some(total) => frame_index.min(total.saturating_sub(1)),
            None => frame_index,
        };

        let key = FrameCacheKey {
            path: meta.path.clone(),
            frame_idx: target_frame,
        };
        if self.frame_cache.contains_key(&key) {
            let tick = self.next_tick();
            let entry = self.frame_cache.get_mut(&key).expect("checked contains_key");
            entry.last_used_tick = tick;
            let img = Arc::clone(&entry.image);
            self.hits += 1;
            return Ok(img);
        }

        self.misses += 1;

        // Reuse open stream if target is next frame or within small forward-skip window
        let can_reuse = self.streams.get(&meta.path).is_some_and(|s| {
            target_frame >= s.next_frame_idx
                && target_frame <= s.next_frame_idx.saturating_add(MAX_FORWARD_SKIP_FRAMES)
        });

        if !can_reuse {
            self.streams.remove(&meta.path);
            self.evict_stream_if_full(&meta.path);
            let spawn_start = if target_frame <= EXACT_START_THRESHOLD_FRAMES {
                0
            } else {
                target_frame
            };
            let tick = self.next_tick();
            let dec = StreamingDecoder::spawn(&meta, spawn_start, tick)?;
            self.streams.insert(meta.path.clone(), dec);
        }

        let mut last_decoded: Option<Arc<DecodedImage>> = None;
        let mut reached_target: Option<Arc<DecodedImage>> = None;
        let mut hit_eof = false;

        {
            let tick = self.next_tick();
            let mut intermediate: Vec<(u64, Arc<DecodedImage>)> = Vec::new();
            {
                let dec = self
                    .streams
                    .get_mut(&meta.path)
                    .expect("stream inserted above");
                dec.last_used_tick = tick;

                while dec.next_frame_idx <= target_frame {
                    let cur_idx = dec.next_frame_idx;
                    match dec.read_next_frame()? {
                        Some(img) => {
                            let arc = Arc::new(img);
                            last_decoded = Some(Arc::clone(&arc));
                            if cur_idx == target_frame {
                                reached_target = Some(Arc::clone(&arc));
                            }
                            intermediate.push((cur_idx, arc));
                        }
                        None => {
                            hit_eof = true;
                            break;
                        }
                    }
                }
            }
            for (idx, arc) in intermediate {
                self.insert_cached_frame(&meta.path, idx, arc);
            }
        }

        if hit_eof {
            self.streams.remove(&meta.path);
        }

        if let Some(img) = reached_target {
            return Ok(img);
        }

        if let Some(fallback) = last_decoded {
            self.insert_cached_frame(&meta.path, target_frame, Arc::clone(&fallback));
            return Ok(fallback);
        }

        // If a fast seek landed right on container EOF (common on the very last frame of VFR/B-frame MP4s),
        // retry once from a slightly earlier timestamp or frame 0.
        if target_frame > 0 {
            let retry_frame = target_frame.saturating_sub((meta.fps.round() as u64 / 4).max(2));
            let tick = self.next_tick();
            let mut dec = StreamingDecoder::spawn(&meta, retry_frame, tick)?;
            let mut last_img: Option<Arc<DecodedImage>> = None;
            while dec.next_frame_idx <= target_frame {
                if let Some(img) = dec.read_next_frame()? {
                    last_img = Some(Arc::new(img));
                } else {
                    break;
                }
            }
            if let Some(img) = last_img {
                self.insert_cached_frame(&meta.path, target_frame, Arc::clone(&img));
                return Ok(img);
            }
        }

        bail!(
            "FFmpeg decoded 0 frames from {} at frame {}",
            meta.path.display(),
            target_frame
        )
    }

    /// Decode the video frame corresponding to `scene_time_sec` using `(start_sec, speed, loop_clip)`.
    /// Returns `(decoded_rgba_image, quantized_clip_frame_index)`.
    pub fn decode_frame_at_time(
        &mut self,
        path: &Path,
        scene_time_sec: f64,
        start_sec: f64,
        speed: f64,
        loop_clip: bool,
    ) -> Result<(Arc<DecodedImage>, u64)> {
        let meta = self.probe_path(path)?;
        let frame_idx = Self::compute_frame_index(&meta, scene_time_sec, start_sec, speed, loop_clip);
        let img = self.decode_frame(path, frame_idx)?;
        Ok((img, frame_idx))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn unique_tmp_mp4(tag: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        PathBuf::from(format!(
            "/var/tmp/vc_test_{}_{}_{}.mp4",
            tag,
            std::process::id(),
            nanos
        ))
    }

    fn synthesize_test_mp4(path: &Path) {
        let status = Command::new("ffmpeg")
            .args([
                "-nostdin",
                "-y",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "testsrc=duration=0.4:size=160x90:rate=30",
                "-pix_fmt",
                "yuv420p",
                "-c:v",
                "libx264",
            ])
            .arg(path)
            .status()
            .expect("spawn ffmpeg to synthesize testsrc mp4");
        assert!(status.success(), "ffmpeg testsrc synthesis failed: {status}");
    }

    #[test]
    fn video_uri_detection_and_query_parsing() {
        assert!(is_video_uri("clips/broll.mp4"));
        assert!(is_video_uri("/var/tmp/ARCHIVAL.MOV"));
        assert!(is_video_uri("clip.webm"));
        assert!(is_video_uri("footage.mkv"));
        assert!(is_video_uri("video://clips/intro.mp4?start=1.25&speed=0.5&loop=false"));
        assert!(is_video_uri("asset://embedded_broll.mp4"));

        assert!(!is_video_uri("photo.png"));
        assert!(!is_video_uri("studio.hdr"));
        assert!(!is_video_uri("procedural://wood_desk"));
        assert!(!is_video_uri(""));

        let parsed = parse_video_uri("video://clips/intro.mp4?start=1.25&speed=0.5&loop=false");
        assert_eq!(parsed.path, "clips/intro.mp4");
        assert_eq!(parsed.start_sec, Some(1.25));
        assert_eq!(parsed.speed, Some(0.5));
        assert_eq!(parsed.loop_clip, Some(false));
    }

    #[test]
    fn dimension_cap_bounds_4k_to_1920_preserving_aspect() {
        assert_eq!(clamp_video_dimensions(160, 90, 1920), (160, 90));
        assert_eq!(clamp_video_dimensions(1920, 1080, 1920), (1920, 1080));
        assert_eq!(clamp_video_dimensions(3840, 2160, 1920), (1920, 1080));
        assert_eq!(clamp_video_dimensions(4000, 3000, 1920), (1920, 1440));
        let (pw, ph) = clamp_video_dimensions(2160, 3840, 1920);
        assert!(pw <= 1920 && ph <= 1920);
        assert_eq!((pw, ph), (1080, 1920));
    }

    #[test]
    fn compute_frame_index_respects_start_speed_and_loop() {
        let meta = VideoClipMeta {
            path: PathBuf::from("dummy.mp4"),
            src_width: 160,
            src_height: 90,
            out_width: 160,
            out_height: 90,
            fps: 30.0,
            duration_sec: 1.0, // 30 frames: 0..=29
        };
        assert_eq!(VideoClipCache::compute_frame_index(&meta, 0.0, 0.0, 1.0, true), 0);
        assert_eq!(VideoClipCache::compute_frame_index(&meta, 0.2, 0.0, 1.0, true), 6);
        assert_eq!(VideoClipCache::compute_frame_index(&meta, 0.2, 0.1, 2.0, true), 15);
        // Loop wraps 1.2s -> 0.2s -> frame 6
        assert_eq!(VideoClipCache::compute_frame_index(&meta, 1.2, 0.0, 1.0, true), 6);
        // Non-looping clamps to final frame (29)
        assert_eq!(VideoClipCache::compute_frame_index(&meta, 1.5, 0.0, 1.0, false), 29);
    }

    #[test]
    fn ffmpeg_decodes_synthetic_mp4_distinct_frames_and_caches_lru() {
        let mp4_path = unique_tmp_mp4("frames");
        synthesize_test_mp4(&mp4_path);

        let mut cache = VideoClipCache::new(1920, 16, 16 * 1024 * 1024);
        let meta = cache.probe_path(&mp4_path).expect("ffprobe synthetic mp4");
        assert_eq!(meta.src_width, 160);
        assert_eq!(meta.src_height, 90);
        assert_eq!(meta.out_width, 160);
        assert_eq!(meta.out_height, 90);
        assert!((meta.fps - 30.0).abs() < 1.0, "expected ~30 fps, got {}", meta.fps);
        assert!(meta.duration_sec >= 0.30, "expected >=0.3s duration, got {}", meta.duration_sec);

        let f0 = cache.decode_frame(&mp4_path, 0).expect("decode frame 0");
        let f6 = cache.decode_frame(&mp4_path, 6).expect("decode frame 6");

        assert_eq!((f0.width, f0.height), (160, 90));
        assert_eq!((f6.width, f6.height), (160, 90));
        assert_eq!(f0.rgba.len(), 160 * 90 * 4);
        assert_eq!(f6.rgba.len(), 160 * 90 * 4);

        // Both frames must be non-blank (non-zero RGB energy and opaque alpha)
        let f0_rgb_sum: u64 = f0.rgba.chunks_exact(4).map(|p| p[0] as u64 + p[1] as u64 + p[2] as u64).sum();
        let f6_rgb_sum: u64 = f6.rgba.chunks_exact(4).map(|p| p[0] as u64 + p[1] as u64 + p[2] as u64).sum();
        assert!(f0_rgb_sum > 10_000, "frame 0 appears blank: rgb_sum={f0_rgb_sum}");
        assert!(f6_rgb_sum > 10_000, "frame 6 appears blank: rgb_sum={f6_rgb_sum}");

        // Frame 0 and frame 6 of testsrc (moving counter & sweep bar) must differ materially
        let diff_pixels = f0
            .rgba
            .chunks_exact(4)
            .zip(f6.rgba.chunks_exact(4))
            .filter(|(a, b)| {
                a[0].abs_diff(b[0]) > 4 || a[1].abs_diff(b[1]) > 4 || a[2].abs_diff(b[2]) > 4
            })
            .count();
        assert!(
            diff_pixels > 50,
            "expected frame 0 and frame 6 to differ significantly, only {diff_pixels} pixels differed"
        );

        // Re-fetching frame 0 and frame 6 must hit the LRU cache
        let hits_before = cache.stats().hits;
        let f0_again = cache.decode_frame(&mp4_path, 0).expect("cached frame 0");
        assert!(Arc::ptr_eq(&f0, &f0_again));
        assert_eq!(cache.stats().hits, hits_before + 1);

        // Time-based decode at t=0.20s (30fps -> frame 6) returns frame 6 cleanly
        let (ft, fidx) = cache
            .decode_frame_at_time(&mp4_path, 0.20, 0.0, 1.0, true)
            .expect("decode at t=0.20s");
        assert_eq!(fidx, 6);
        assert!(Arc::ptr_eq(&f6, &ft));

        drop(cache);
        let _ = std::fs::remove_file(&mp4_path);
    }

    #[test]
    fn image_node_serde_defaults_and_vello_video_render_respect_trust_gate() {
        use crate::assets::AssetLibrary;
        use crate::fonts::FontLibrary;
        use crate::ir::{CanvasConfig, ColorTrack, Node, NodeKind, SceneIr};
        use crate::layout::compute_scene_layout_with_assets;
        use crate::render::append_frame_scene_with_assets;
        use std::collections::BTreeMap;
        use vello::Scene;

        let mp4_path = unique_tmp_mp4("node_render");
        synthesize_test_mp4(&mp4_path);

        // Backwards-compatible JSON without video_start_sec / video_speed / video_loop
        let node_json = serde_json::json!({
            "type": "image",
            "src": mp4_path.to_string_lossy().to_string(),
            "style": { "width": 320 }
        });
        let node: Node = serde_json::from_value(node_json).expect("deserialize legacy Image node");
        match &node.kind {
            NodeKind::Image {
                video_start_sec,
                video_speed,
                video_loop,
                ..
            } => {
                assert_eq!(*video_start_sec, 0.0);
                assert_eq!(*video_speed, 1.0);
                assert!(*video_loop);
            }
            other => panic!("expected NodeKind::Image, got {other:?}"),
        }

        let scene_ir = SceneIr {
            version: 1,
            canvas: CanvasConfig {
                width: 640,
                height: 360,
                fps: 30,
                duration_frames: 12,
                bg_color: ColorTrack::Static("#0B101B".to_string()),
            },
            fonts: HashMap::new(),
            meta: None,
            cinema: None,
            shader: None,
            grade: None,
            backdrops: Vec::new(),
            nodes: vec![node],
        };

        let mut fonts = FontLibrary::new(HashMap::new());
        let mut trusted = AssetLibrary::default();
        let boxes = compute_scene_layout_with_assets(&scene_ir, &mut fonts, Some(&mut trusted), 0.0)
            .expect("layout video Image node");
        // Width 320 with 160x90 (16:9) video -> height 180
        assert!((boxes[0].width - 320.0).abs() < 0.5);
        assert!((boxes[0].height - 180.0).abs() < 0.5);

        let mut sc0 = Scene::new();
        let mut sc6 = Scene::new();
        append_frame_scene_with_assets(&scene_ir, &mut fonts, Some(&mut trusted), 0, &mut sc0, None, None, 1.0, None)
            .expect("encode video frame 0");
        append_frame_scene_with_assets(&scene_ir, &mut fonts, Some(&mut trusted), 6, &mut sc6, None, None, 1.0, None)
            .expect("encode video frame 6");
        assert!(!sc0.encoding().is_empty());
        assert!(!sc6.encoding().is_empty());

        // Untrusted AssetLibrary must fail-closed on external video file
        let mut untrusted = AssetLibrary::new(BTreeMap::new(), None, false);
        let mut sc_blocked = Scene::new();
        assert!(
            append_frame_scene_with_assets(
                &scene_ir,
                &mut fonts,
                Some(&mut untrusted),
                0,
                &mut sc_blocked,
                None,
                None,
                1.0,
                None
            )
            .is_err(),
            "untrusted AssetLibrary must refuse external .mp4 B-roll"
        );

        let _ = std::fs::remove_file(&mp4_path);
    }
}
