//! Pure-Rust zero-dependency 48 kHz stereo audio mixer, PCM 16-bit WAV I/O,
//! smoothed RMS sidechain ducking, and deterministic procedural Foley SFX.

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use std::f64::consts::{FRAC_1_SQRT_2, PI, TAU};
use std::fs::File;
use std::io::{BufWriter, Write};
use std::path::Path;

/// Standard mastering sample rate (48 kHz).
pub const DEFAULT_SAMPLE_RATE: u32 = 48_000;

/// Soft peak limiter ceiling (~-0.45 dBFS).
pub const PEAK_LIMITER_CEILING: f32 = 0.95;

fn default_sample_rate() -> u32 {
    DEFAULT_SAMPLE_RATE
}

fn default_voice_gain() -> f32 {
    0.96
}

fn default_bed_gain() -> f32 {
    0.22
}

fn default_sfx_gain() -> f32 {
    0.50
}

fn default_duck_floor() -> f32 {
    0.20
}

fn default_duck_strength() -> f32 {
    7.5
}

fn default_one_f32() -> f32 {
    1.0
}

fn default_chime_freq() -> f32 {
    660.0
}

fn default_chime_dur() -> f32 {
    0.55
}

fn default_pitch_mul() -> f32 {
    1.0
}

fn default_sonar_freq() -> f32 {
    920.0
}

/// Deterministic XorShift64 PRNG for reproducible procedural Foley synthesis.
#[derive(Debug, Clone)]
pub struct XorShift64 {
    state: u64,
}

impl XorShift64 {
    pub fn new(seed: u64) -> Self {
        Self {
            state: if seed == 0 {
                0x9E37_79B9_7F4A_7C15
            } else {
                seed
            },
        }
    }

    #[inline]
    pub fn next_u64(&mut self) -> u64 {
        let mut x = self.state;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.state = x;
        x
    }

    /// Uniform float in `[0.0, 1.0)`.
    #[inline]
    pub fn next_f32(&mut self) -> f32 {
        ((self.next_u64() >> 40) as f32) * (1.0 / 16_777_216.0)
    }

    /// Uniform float in `[lo, hi)`.
    #[inline]
    pub fn uniform(&mut self, lo: f32, hi: f32) -> f32 {
        lo + (hi - lo) * self.next_f32()
    }

    /// Standard normal `N(0, 1)` sample via Box-Muller transform.
    #[inline]
    pub fn next_normal(&mut self) -> f32 {
        let u1 = (self.next_f32() as f64).max(1e-7);
        let u2 = self.next_f32() as f64;
        ((-2.0 * u1.ln()).sqrt() * (TAU * u2).cos()) as f32
    }
}

/// Procedural Foley and harmonic sound-effect families.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum SfxKind {
    PaperSwish,
    StampThud,
    LaserSlice,
    Chime {
        #[serde(default = "default_chime_freq")]
        freq_hz: f32,
        #[serde(default = "default_chime_dur")]
        dur_s: f32,
    },
    BitCascade {
        #[serde(default = "default_pitch_mul")]
        pitch_mul: f32,
    },
    SonarPing {
        #[serde(default = "default_sonar_freq")]
        freq_hz: f32,
    },
}

/// Single timed procedural SFX cue on the stereo mix timeline.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SfxEvent {
    pub time_sec: f64,
    pub kind: SfxKind,
    /// Stereo pan in `[-1.0, 1.0]` (`-1.0` = hard left, `0.0` = center, `+1.0` = hard right).
    #[serde(default)]
    pub pan: f32,
    #[serde(default = "default_one_f32")]
    pub gain: f32,
}

/// Declarative multi-bus audio mastering specification (voice + ducked bed + procedural SFX).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AudioMapSpec {
    #[serde(default = "default_sample_rate")]
    pub sample_rate: u32,
    /// Total output duration in seconds; if `<= 0.0`, inferred from voice, bed, and SFX lengths.
    #[serde(default)]
    pub duration_sec: f64,
    #[serde(default)]
    pub voice_wav: Option<String>,
    #[serde(default)]
    pub bed_wav: Option<String>,
    #[serde(default = "default_voice_gain")]
    pub voice_gain: f32,
    #[serde(default = "default_bed_gain")]
    pub bed_gain: f32,
    #[serde(default = "default_sfx_gain")]
    pub sfx_gain: f32,
    /// Minimum bed attenuation factor under loud narration (e.g. `0.20` = ~-14 dB ducking floor).
    #[serde(default = "default_duck_floor")]
    pub duck_floor: f32,
    /// Sidechain sensitivity multiplier applied to voice RMS envelope.
    #[serde(default = "default_duck_strength")]
    pub duck_strength: f32,
    #[serde(default)]
    pub sfx: Vec<SfxEvent>,
}

impl Default for AudioMapSpec {
    fn default() -> Self {
        Self {
            sample_rate: default_sample_rate(),
            duration_sec: 0.0,
            voice_wav: None,
            bed_wav: None,
            voice_gain: default_voice_gain(),
            bed_gain: default_bed_gain(),
            sfx_gain: default_sfx_gain(),
            duck_floor: default_duck_floor(),
            duck_strength: default_duck_strength(),
            sfx: Vec::new(),
        }
    }
}

/// Summary metering statistics returned by [`mix_audio_map`].
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AudioMixStats {
    pub duration_sec: f64,
    pub mean_db: f64,
    pub peak_db: f64,
    pub samples: usize,
}

#[derive(Debug, Clone, Copy)]
struct WavFmt {
    channels: u16,
    sample_rate: u32,
    bits_per_sample: u16,
    is_float: bool,
}

struct ParsedWav<'a> {
    fmt: WavFmt,
    data: &'a [u8],
}

fn parse_wav_bytes(bytes: &[u8]) -> Result<ParsedWav<'_>> {
    if bytes.len() < 12 {
        bail!("WAV file is too short ({} bytes)", bytes.len());
    }
    if &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        bail!("Invalid WAV header: expected RIFF/WAVE magic");
    }

    let mut fmt: Option<WavFmt> = None;
    let mut data_slice: Option<&[u8]> = None;

    let mut offset = 12usize;
    while offset + 8 <= bytes.len() {
        let chunk_id = &bytes[offset..offset + 4];
        let chunk_size = u32::from_le_bytes([
            bytes[offset + 4],
            bytes[offset + 5],
            bytes[offset + 6],
            bytes[offset + 7],
        ]) as usize;
        let data_start = offset + 8;

        if chunk_id == b"fmt " {
            if chunk_size < 16 || data_start.saturating_add(chunk_size) > bytes.len() {
                bail!("Truncated WAV `fmt ` chunk (size={chunk_size})");
            }
            let d = &bytes[data_start..data_start + chunk_size];
            let audio_format = u16::from_le_bytes([d[0], d[1]]);
            let channels = u16::from_le_bytes([d[2], d[3]]);
            let sample_rate = u32::from_le_bytes([d[4], d[5], d[6], d[7]]);
            let bits_per_sample = u16::from_le_bytes([d[14], d[15]]);

            if channels == 0 || sample_rate == 0 {
                bail!("Invalid WAV format: channels={channels}, sample_rate={sample_rate}");
            }

            let is_float = match audio_format {
                1 => {
                    if bits_per_sample != 16 {
                        bail!("Unsupported PCM bit depth {bits_per_sample} (expected 16-bit PCM)");
                    }
                    false
                }
                3 => {
                    if bits_per_sample != 32 {
                        bail!(
                            "Unsupported IEEE float bit depth {bits_per_sample} (expected 32-bit float)"
                        );
                    }
                    true
                }
                0xFFFE if chunk_size >= 40 => {
                    let sub_tag = u16::from_le_bytes([d[24], d[25]]);
                    match sub_tag {
                        1 if bits_per_sample == 16 => false,
                        3 if bits_per_sample == 32 => true,
                        _ => bail!(
                            "Unsupported WAVE_FORMAT_EXTENSIBLE subformat={sub_tag}, bits={bits_per_sample}"
                        ),
                    }
                }
                other => bail!("Unsupported WAV audio format tag 0x{other:04X}"),
            };

            fmt = Some(WavFmt {
                channels,
                sample_rate,
                bits_per_sample,
                is_float,
            });
        } else if chunk_id == b"data" {
            let data_end = data_start.saturating_add(chunk_size).min(bytes.len());
            data_slice = Some(&bytes[data_start..data_end]);
        }

        // RIFF chunks are word-aligned (padded by 1 byte if odd-sized).
        let padded = chunk_size.saturating_add(chunk_size & 1);
        match data_start.checked_add(padded) {
            Some(next) if next > offset => offset = next,
            _ => break,
        }
    }

    let fmt = fmt.context("WAV file missing `fmt ` chunk")?;
    let data = data_slice.context("WAV file missing `data` chunk")?;
    Ok(ParsedWav { fmt, data })
}

#[inline]
fn decode_sample(frame: &[u8], ch_idx: usize, fmt: WavFmt) -> f32 {
    if fmt.is_float {
        let base = ch_idx * 4;
        let v = f32::from_le_bytes([
            frame[base],
            frame[base + 1],
            frame[base + 2],
            frame[base + 3],
        ]);
        if v.is_finite() { v } else { 0.0 }
    } else {
        let base = ch_idx * 2;
        let v = i16::from_le_bytes([frame[base], frame[base + 1]]);
        (v as f32) / 32768.0
    }
}

/// Read a PCM 16-bit (or 32-bit float) WAV file into a mono `f32` vector in `[-1.0, 1.0]`.
///
/// Multi-channel inputs are averaged down to mono. Returns `(sample_rate, samples)`.
pub fn read_wav_mono_f32(path: &Path) -> Result<(u32, Vec<f32>)> {
    let bytes = std::fs::read(path)
        .with_context(|| format!("Failed reading WAV file {}", path.display()))?;
    let wav = parse_wav_bytes(&bytes)
        .with_context(|| format!("Failed parsing WAV file {}", path.display()))?;
    let ch = wav.fmt.channels as usize;
    let bytes_per_sample = (wav.fmt.bits_per_sample / 8) as usize;
    let frame_stride = ch * bytes_per_sample;
    if frame_stride == 0 {
        bail!("Invalid WAV frame stride 0 in {}", path.display());
    }

    let frame_count = wav.data.len() / frame_stride;
    let mut out = Vec::with_capacity(frame_count);
    let inv_ch = 1.0 / (ch as f32);

    for frame in wav.data.chunks_exact(frame_stride) {
        let mut acc = 0.0_f32;
        for c in 0..ch {
            acc += decode_sample(frame, c, wav.fmt);
        }
        out.push(acc * inv_ch);
    }

    Ok((wav.fmt.sample_rate, out))
}

/// Read a PCM 16-bit (or 32-bit float) WAV file into separate stereo `(left, right)` `f32` buffers.
///
/// Mono inputs are duplicated into both channels; multi-channel inputs take channels `0` and `1`.
/// Returns `(sample_rate, left, right)`.
pub fn read_wav_stereo_f32(path: &Path) -> Result<(u32, Vec<f32>, Vec<f32>)> {
    let bytes = std::fs::read(path)
        .with_context(|| format!("Failed reading WAV file {}", path.display()))?;
    let wav = parse_wav_bytes(&bytes)
        .with_context(|| format!("Failed parsing WAV file {}", path.display()))?;
    let ch = wav.fmt.channels as usize;
    let bytes_per_sample = (wav.fmt.bits_per_sample / 8) as usize;
    let frame_stride = ch * bytes_per_sample;
    if frame_stride == 0 {
        bail!("Invalid WAV frame stride 0 in {}", path.display());
    }

    let frame_count = wav.data.len() / frame_stride;
    let mut left = Vec::with_capacity(frame_count);
    let mut right = Vec::with_capacity(frame_count);

    for frame in wav.data.chunks_exact(frame_stride) {
        let l = decode_sample(frame, 0, wav.fmt);
        let r = if ch >= 2 {
            decode_sample(frame, 1, wav.fmt)
        } else {
            l
        };
        left.push(l);
        right.push(r);
    }

    Ok((wav.fmt.sample_rate, left, right))
}

/// Write stereo `f32` channels (`[-1.0, 1.0]`) to a standard 16-bit signed PCM RIFF/WAVE file.
pub fn write_wav_stereo_16(
    path: &Path,
    sample_rate: u32,
    left: &[f32],
    right: &[f32],
) -> Result<()> {
    if sample_rate == 0 {
        bail!("WAV sample_rate must be positive");
    }
    if left.len() != right.len() {
        bail!(
            "Stereo channel length mismatch: left={} vs right={}",
            left.len(),
            right.len()
        );
    }

    if let Some(parent) = path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent)
            .with_context(|| format!("Failed creating WAV directory {}", parent.display()))?;
    }

    let data_bytes_u64 = (left.len() as u64)
        .checked_mul(4)
        .context("WAV payload exceeds u64 size")?;
    let data_bytes = u32::try_from(data_bytes_u64)
        .context("WAV data chunk exceeds 4 GiB RIFF limit")?;
    let riff_size = 36u32
        .checked_add(data_bytes)
        .context("WAV RIFF chunk exceeds 4 GiB limit")?;
    let byte_rate = sample_rate
        .checked_mul(4)
        .context("WAV byte_rate overflow")?;

    let file = File::create(path)
        .with_context(|| format!("Failed creating WAV file {}", path.display()))?;
    let mut w = BufWriter::with_capacity(256 * 1024, file);

    w.write_all(b"RIFF")?;
    w.write_all(&riff_size.to_le_bytes())?;
    w.write_all(b"WAVE")?;
    w.write_all(b"fmt ")?;
    w.write_all(&16u32.to_le_bytes())?; // PCM fmt chunk size
    w.write_all(&1u16.to_le_bytes())?; // AudioFormat = 1 (PCM)
    w.write_all(&2u16.to_le_bytes())?; // NumChannels = 2 (stereo)
    w.write_all(&sample_rate.to_le_bytes())?;
    w.write_all(&byte_rate.to_le_bytes())?;
    w.write_all(&4u16.to_le_bytes())?; // BlockAlign = 2 * 2
    w.write_all(&16u16.to_le_bytes())?; // BitsPerSample = 16
    w.write_all(b"data")?;
    w.write_all(&data_bytes.to_le_bytes())?;

    for (&l, &r) in left.iter().zip(right.iter()) {
        let ls = if l.is_finite() {
            l.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        let rs = if r.is_finite() {
            r.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        let l16 = (ls * 32767.0).round() as i16;
        let r16 = (rs * 32767.0).round() as i16;
        w.write_all(&l16.to_le_bytes())?;
        w.write_all(&r16.to_le_bytes())?;
    }

    w.flush()
        .with_context(|| format!("Failed flushing WAV file {}", path.display()))?;
    Ok(())
}

/// 2nd-order Direct Form II Transposed biquad filter in `f64` for drift-free low-frequency precision.
#[derive(Debug, Clone, Copy)]
struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    z1: f64,
    z2: f64,
}

impl Biquad {
    fn lowpass_butterworth(cutoff_hz: f64, sample_rate: f64) -> Self {
        let fc = cutoff_hz.clamp(0.5, sample_rate * 0.46);
        let w0 = TAU * fc / sample_rate;
        let cos_w0 = w0.cos();
        let sin_w0 = w0.sin();
        let alpha = sin_w0 / (2.0 * FRAC_1_SQRT_2);
        // (1 - cos(w0)) / 2 == sin^2(w0 / 2), avoiding cancellation near DC.
        let half_omc = (0.5 * w0).sin().powi(2);

        let a0 = 1.0 + alpha;
        Self {
            b0: half_omc / a0,
            b1: (2.0 * half_omc) / a0,
            b2: half_omc / a0,
            a1: (-2.0 * cos_w0) / a0,
            a2: (1.0 - alpha) / a0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    fn highpass_butterworth(cutoff_hz: f64, sample_rate: f64) -> Self {
        let fc = cutoff_hz.clamp(0.5, sample_rate * 0.46);
        let w0 = TAU * fc / sample_rate;
        let cos_w0 = w0.cos();
        let sin_w0 = w0.sin();
        let alpha = sin_w0 / (2.0 * FRAC_1_SQRT_2);
        // (1 + cos(w0)) / 2 == cos^2(w0 / 2).
        let half_opc = (0.5 * w0).cos().powi(2);

        let a0 = 1.0 + alpha;
        Self {
            b0: half_opc / a0,
            b1: (-2.0 * half_opc) / a0,
            b2: half_opc / a0,
            a1: (-2.0 * cos_w0) / a0,
            a2: (1.0 - alpha) / a0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    /// Initialize filter state to steady-state DC value `val` (eliminates startup transient).
    fn set_steady_state(&mut self, val: f64) {
        self.z2 = (self.b2 - self.a2) * val;
        self.z1 = (self.b1 - self.a1) * val + self.z2;
    }

    #[inline]
    fn process(&mut self, x: f64) -> f64 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }
}

fn apply_bandpass_in_place(buf: &mut [f32], lo_hz: f64, hi_hz: f64, sample_rate: f64) {
    let lo = lo_hz.clamp(20.0, sample_rate * 0.44);
    let hi = hi_hz.clamp((lo + 20.0).min(sample_rate * 0.46), sample_rate * 0.46);
    let mut hp = Biquad::highpass_butterworth(lo, sample_rate);
    let mut lp = Biquad::lowpass_butterworth(hi, sample_rate);
    for s in buf.iter_mut() {
        let y = lp.process(hp.process(*s as f64));
        *s = y as f32;
    }
}

fn resample_linear(samples: &[f32], src_sr: u32, dst_sr: u32) -> Vec<f32> {
    if samples.is_empty() || src_sr == dst_sr || src_sr == 0 || dst_sr == 0 {
        return samples.to_vec();
    }
    let dst_len = ((samples.len() as f64) * (dst_sr as f64) / (src_sr as f64))
        .round()
        .max(1.0) as usize;
    let ratio = (src_sr as f64) / (dst_sr as f64);
    let last = samples.len() - 1;
    let mut out = Vec::with_capacity(dst_len);
    for i in 0..dst_len {
        let pos = (i as f64) * ratio;
        let idx = (pos.floor() as usize).min(last);
        let next = (idx + 1).min(last);
        let frac = (pos - (idx as f64)).clamp(0.0, 1.0) as f32;
        out.push(samples[idx] + (samples[next] - samples[idx]) * frac);
    }
    out
}

#[inline]
fn smoothstep(x: f64) -> f64 {
    let c = x.clamp(0.0, 1.0);
    c * c * (3.0 - 2.0 * c)
}

fn sfx_duration_sec(kind: &SfxKind) -> f64 {
    match *kind {
        SfxKind::PaperSwish => 0.22,
        SfxKind::StampThud => 0.26,
        SfxKind::LaserSlice => 0.34,
        SfxKind::Chime { dur_s, .. } => {
            if dur_s.is_finite() {
                (dur_s as f64).clamp(0.02, 10.0)
            } else {
                0.55
            }
        }
        SfxKind::BitCascade { .. } => 0.22,
        SfxKind::SonarPing { .. } => 0.40,
    }
}

/// Synthesize a mono procedural Foley or harmonic SFX waveform at `sample_rate`.
pub fn synthesize_sfx(kind: &SfxKind, sample_rate: u32, rng: &mut XorShift64) -> Vec<f32> {
    let sr = sample_rate.max(8_000) as f64;
    let dur = sfx_duration_sec(kind);
    let n = ((dur * sr).round() as usize).max(1);

    match *kind {
        SfxKind::PaperSwish => {
            let mut noise = vec![0.0_f32; n];
            for s in &mut noise {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut noise, 900.0, 3800.0, sr);
            for (i, s) in noise.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let env = smoothstep(t / 0.04) * (-t / 0.08).exp() * 0.24;
                *s = ((*s as f64) * env) as f32;
            }
            noise
        }
        SfxKind::StampThud => {
            let mut click = vec![0.0_f32; n];
            for s in &mut click {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut click, 700.0, 2600.0, sr);

            let mut out = vec![0.0_f32; n];
            let mut phase = 0.0_f64;
            for i in 0..n {
                let t = (i as f64) / sr;
                let f = 135.0 * (-t * 18.0).exp() + 46.0;
                phase += TAU * f / sr;
                let body = phase.sin() * (-t * 14.0).exp();
                let c = (click[i] as f64) * (-t * 65.0).exp();
                out[i] = (0.42 * body + 0.22 * c) as f32;
            }
            out
        }
        SfxKind::LaserSlice => {
            let mut air = vec![0.0_f32; n];
            for s in &mut air {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut air, 1800.0, 5600.0, sr);

            let mut out = vec![0.0_f32; n];
            let mut phase = 0.0_f64;
            for i in 0..n {
                let t = (i as f64) / sr;
                let f = 1600.0 * (-t * 9.0).exp() + 180.0;
                phase += TAU * f / sr;
                let tone = phase.sin() * smoothstep(t / 0.015) * (-t * 10.0).exp();
                let a = (air[i] as f64) * (-t * 18.0).exp();
                let sub = (TAU * 68.0 * t).sin() * (-t * 11.0).exp();
                out[i] = (0.20 * tone + 0.14 * a + 0.30 * sub) as f32;
            }
            out
        }
        SfxKind::Chime { freq_hz, .. } => {
            let f = if freq_hz.is_finite() {
                (freq_hz as f64).clamp(20.0, sr * 0.45)
            } else {
                660.0
            };
            let mut out = vec![0.0_f32; n];
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let env = smoothstep(t / 0.008) * (-t / 0.19).exp();
                let sig = 0.74 * (TAU * f * t).sin()
                    + 0.20 * (TAU * f * 2.0 * t).sin() * (-t * 6.0).exp()
                    + 0.06 * (TAU * f * 3.0 * t).sin() * (-t * 12.0).exp();
                *sample = (sig * env * 0.14) as f32;
            }
            out
        }
        SfxKind::BitCascade { pitch_mul } => {
            let pm = if pitch_mul.is_finite() && pitch_mul > 0.0 {
                (pitch_mul as f64).clamp(0.1, 8.0)
            } else {
                1.0
            };
            let mut out = vec![0.0_f32; n];
            let grain_len = (0.06 * sr) as usize;
            for k in 0..7usize {
                let s0 = ((k as f64) * 0.022 * sr) as usize;
                let m = grain_len.min(n.saturating_sub(s0));
                if m == 0 {
                    break;
                }
                let jitter = rng.uniform(0.95, 1.06) as f64;
                let f = ((420.0 + (k as f64) * 95.0) * pm * jitter).clamp(40.0, sr * 0.45);
                for j in 0..m {
                    let t = (j as f64) / sr;
                    let v = (TAU * f * t).sin() * (-t * 48.0).exp() * 0.11;
                    out[s0 + j] += v as f32;
                }
            }
            out
        }
        SfxKind::SonarPing { freq_hz } => {
            let f = if freq_hz.is_finite() {
                (freq_hz as f64).clamp(20.0, sr * 0.45)
            } else {
                920.0
            };
            let mut out = vec![0.0_f32; n];
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let env = smoothstep(t / 0.006) * (-t / 0.12).exp();
                *sample = ((TAU * f * t).sin() * env * 0.14) as f32;
            }
            out
        }
    }
}

/// Compute a smooth RMS sidechain ducking gain curve in `[duck_floor, 1.0]` from a mono voice bus.
///
/// Uses an O(N) centered 180 ms RMS window followed by a 6 Hz 2nd-order Butterworth lowpass filter
/// initialized to steady-state DC so bed gain transitions cleanly without clicks or startup dips.
pub fn compute_sidechain_duck_envelope(
    voice: &[f32],
    sample_rate: u32,
    duck_floor: f32,
    duck_strength: f32,
) -> Vec<f32> {
    let n = voice.len();
    if n == 0 {
        return Vec::new();
    }

    let floor = duck_floor.clamp(0.0, 1.0);
    let strength = duck_strength.max(0.0);
    let sr = sample_rate.max(1) as f64;
    let win = ((0.18 * sr).round() as usize).max(1);
    let half = win / 2;

    // Prefix sum of squared voice amplitude in f64 for O(N) sliding RMS.
    let mut prefix = Vec::with_capacity(n + 1);
    prefix.push(0.0_f64);
    let mut acc = 0.0_f64;
    for &s in voice {
        let v = if s.is_finite() { s as f64 } else { 0.0 };
        acc += v * v;
        prefix.push(acc);
    }

    let mut duck = vec![1.0_f32; n];
    for (i, slot) in duck.iter_mut().enumerate() {
        let lo = i.saturating_sub(half);
        let hi = (i + win - half).min(n);
        let count = (hi - lo).max(1) as f64;
        let mean_sq = ((prefix[hi] - prefix[lo]) / count).max(0.0);
        let rms = (mean_sq + 1e-8).sqrt() as f32;
        *slot = (1.0 - rms * strength).clamp(floor, 1.0);
    }

    // Smooth ducking envelope with a 6 Hz 2nd-order Butterworth lowpass filter.
    let mut lp = Biquad::lowpass_butterworth(6.0, sr);
    lp.set_steady_state(duck[0] as f64);
    for slot in &mut duck {
        let smoothed = lp.process(*slot as f64) as f32;
        *slot = smoothed.clamp(floor, 1.0);
    }

    duck
}

fn fit_to_len(mut buf: Vec<f32>, len: usize) -> Vec<f32> {
    buf.resize(len, 0.0);
    buf
}

/// Mix voice, sidechain-ducked stereo music bed, and constant-power panned procedural SFX into
/// a 16-bit stereo WAV file with soft peak limiting (`0.95`), returning loudness/peak stats.
pub fn mix_audio_map(spec: &AudioMapSpec, out_wav: &Path) -> Result<AudioMixStats> {
    let sr = if spec.sample_rate == 0 {
        DEFAULT_SAMPLE_RATE
    } else {
        spec.sample_rate
    };

    let voice_loaded = match &spec.voice_wav {
        Some(p) => {
            let (src_sr, mono) = read_wav_mono_f32(Path::new(p))
                .with_context(|| format!("Failed loading voice WAV `{p}`"))?;
            Some(resample_linear(&mono, src_sr, sr))
        }
        None => None,
    };

    let bed_loaded = match &spec.bed_wav {
        Some(p) => {
            let (src_sr, l, r) = read_wav_stereo_f32(Path::new(p))
                .with_context(|| format!("Failed loading bed WAV `{p}`"))?;
            Some((
                resample_linear(&l, src_sr, sr),
                resample_linear(&r, src_sr, sr),
            ))
        }
        None => None,
    };

    let n = if spec.duration_sec > 0.0 {
        ((spec.duration_sec * (sr as f64)).round() as usize).max(1)
    } else {
        let mut inferred = 0usize;
        if let Some(v) = &voice_loaded {
            inferred = inferred.max(v.len());
        }
        if let Some((bl, _)) = &bed_loaded {
            inferred = inferred.max(bl.len());
        }
        for ev in &spec.sfx {
            let end_s = (ev.time_sec + sfx_duration_sec(&ev.kind)).max(0.0);
            inferred = inferred.max((end_s * (sr as f64)).ceil() as usize);
        }
        inferred
    };

    if n == 0 {
        bail!(
            "Audio mix duration resolved to 0 samples; set `duration_sec > 0`, `voice_wav`, `bed_wav`, or `sfx`"
        );
    }

    let voice_buf = match voice_loaded {
        Some(v) => fit_to_len(v, n),
        None => vec![0.0_f32; n],
    };

    let (bed_l, bed_r) = match bed_loaded {
        Some((l, r)) => (fit_to_len(l, n), fit_to_len(r, n)),
        None => (vec![0.0_f32; n], vec![0.0_f32; n]),
    };

    let duck = if spec.bed_wav.is_some() && spec.bed_gain.abs() > 1e-6 && spec.voice_wav.is_some() {
        compute_sidechain_duck_envelope(&voice_buf, sr, spec.duck_floor, spec.duck_strength)
    } else {
        vec![1.0_f32; n]
    };

    // Synthesize and constant-power pan all procedural SFX events.
    let mut sfx_l = vec![0.0_f32; n];
    let mut sfx_r = vec![0.0_f32; n];
    let mut rng = XorShift64::new(7711);

    for ev in &spec.sfx {
        let sig = synthesize_sfx(&ev.kind, sr, &mut rng);
        if sig.is_empty() || !ev.time_sec.is_finite() {
            continue;
        }
        let start_idx = (ev.time_sec * (sr as f64)).round() as isize;
        if start_idx >= (n as isize) {
            continue;
        }
        let (dst_start, src_start) = if start_idx < 0 {
            (0usize, (-start_idx) as usize)
        } else {
            (start_idx as usize, 0usize)
        };
        if src_start >= sig.len() {
            continue;
        }
        let count = (sig.len() - src_start).min(n - dst_start);
        let gain = if ev.gain.is_finite() { ev.gain } else { 1.0 };
        let pan = if ev.pan.is_finite() {
            ev.pan.clamp(-1.0, 1.0)
        } else {
            0.0
        };
        // Constant-power pan law: cos^2(ang) + sin^2(ang) == 1.0
        let ang = ((pan + 1.0) as f64) * (PI * 0.25);
        let gl = (gain as f64 * ang.cos()) as f32;
        let gr = (gain as f64 * ang.sin()) as f32;

        for k in 0..count {
            let s = sig[src_start + k];
            sfx_l[dst_start + k] += s * gl;
            sfx_r[dst_start + k] += s * gr;
        }
    }

    // Sum buses and measure pre-limiter peak.
    let mut mix_l = vec![0.0_f32; n];
    let mut mix_r = vec![0.0_f32; n];
    let mut peak = 0.0_f32;

    for i in 0..n {
        let v = voice_buf[i] * spec.voice_gain;
        let d = duck[i];
        let mut l = v + bed_l[i] * spec.bed_gain * d + sfx_l[i] * spec.sfx_gain;
        let mut r = v + bed_r[i] * spec.bed_gain * d + sfx_r[i] * spec.sfx_gain;
        if !l.is_finite() {
            l = 0.0;
        }
        if !r.is_finite() {
            r = 0.0;
        }
        mix_l[i] = l;
        mix_r[i] = r;
        peak = peak.max(l.abs()).max(r.abs());
    }

    // Soft peak limiter at 0.95 preserving relative bus balance without clipping distortion.
    if peak > PEAK_LIMITER_CEILING {
        let scale = PEAK_LIMITER_CEILING / peak;
        for i in 0..n {
            mix_l[i] *= scale;
            mix_r[i] *= scale;
        }
        peak = PEAK_LIMITER_CEILING;
    }

    // Compute stereo RMS & peak dBFS metering.
    let mut sum_sq = 0.0_f64;
    for i in 0..n {
        let l = mix_l[i] as f64;
        let r = mix_r[i] as f64;
        sum_sq += l * l + r * r;
    }
    let rms = (sum_sq / (2.0 * (n as f64))).sqrt();
    let mean_db = if rms > 1e-12 {
        20.0 * rms.log10()
    } else {
        -120.0
    };
    let peak_db = if (peak as f64) > 1e-12 {
        20.0 * (peak as f64).log10()
    } else {
        -120.0
    };

    write_wav_stereo_16(out_wav, sr, &mix_l, &mix_r)?;

    Ok(AudioMixStats {
        duration_sec: (n as f64) / (sr as f64),
        mean_db,
        peak_db,
        samples: n,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    fn test_temp_path(label: &str) -> PathBuf {
        let dir = Path::new("/var/tmp");
        let base = if dir.is_dir() {
            dir.to_path_buf()
        } else {
            std::env::temp_dir()
        };
        base.join(format!(
            "vello_motion_audio_{}_{label}.wav",
            std::process::id()
        ))
    }

    #[test]
    fn wav_stereo_and_mono_roundtrip() {
        let path = test_temp_path("roundtrip");
        let sr = 48_000u32;
        let n = 4800usize; // 100 ms
        let mut left = Vec::with_capacity(n);
        let mut right = Vec::with_capacity(n);
        for i in 0..n {
            let t = (i as f64) / (sr as f64);
            left.push((0.5 * (TAU * 440.0 * t).sin()) as f32);
            right.push((0.25 * (TAU * 880.0 * t).cos()) as f32);
        }

        write_wav_stereo_16(&path, sr, &left, &right).expect("write stereo wav");

        let (read_sr, rl, rr) = read_wav_stereo_f32(&path).expect("read stereo wav");
        assert_eq!(read_sr, sr);
        assert_eq!(rl.len(), n);
        assert_eq!(rr.len(), n);
        for i in 0..n {
            assert!(
                (rl[i] - left[i]).abs() < 1e-4,
                "left mismatch at {i}: {} vs {}",
                rl[i],
                left[i]
            );
            assert!(
                (rr[i] - right[i]).abs() < 1e-4,
                "right mismatch at {i}: {} vs {}",
                rr[i],
                right[i]
            );
        }

        let (mono_sr, mono) = read_wav_mono_f32(&path).expect("read mono wav");
        assert_eq!(mono_sr, sr);
        assert_eq!(mono.len(), n);
        for i in 0..n {
            let expected = 0.5 * (left[i] + right[i]);
            assert!(
                (mono[i] - expected).abs() < 1e-4,
                "mono mismatch at {i}: {} vs {expected}",
                mono[i]
            );
        }

        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn procedural_sfx_are_nonzero_finite_and_deterministic() {
        let kinds = [
            SfxKind::PaperSwish,
            SfxKind::StampThud,
            SfxKind::LaserSlice,
            SfxKind::Chime {
                freq_hz: 660.0,
                dur_s: 0.45,
            },
            SfxKind::BitCascade { pitch_mul: 1.12 },
            SfxKind::SonarPing { freq_hz: 920.0 },
        ];

        for (idx, kind) in kinds.iter().enumerate() {
            let mut rng_a = XorShift64::new(1000 + idx as u64);
            let mut rng_b = XorShift64::new(1000 + idx as u64);
            let a = synthesize_sfx(kind, DEFAULT_SAMPLE_RATE, &mut rng_a);
            let b = synthesize_sfx(kind, DEFAULT_SAMPLE_RATE, &mut rng_b);

            assert!(!a.is_empty(), "SFX {kind:?} produced empty buffer");
            assert_eq!(a, b, "SFX {kind:?} was not deterministic");

            let mut peak = 0.0_f32;
            for &s in &a {
                assert!(s.is_finite(), "SFX {kind:?} emitted non-finite sample");
                peak = peak.max(s.abs());
            }
            assert!(
                peak > 0.01 && peak <= 2.0,
                "SFX {kind:?} unexpected peak amplitude {peak}"
            );
        }
    }

    #[test]
    fn sidechain_ducking_attenuates_bed_under_loud_voice() {
        let voice_path = test_temp_path("duck_voice");
        let bed_path = test_temp_path("duck_bed");
        let out_path = test_temp_path("duck_mix");

        let sr = DEFAULT_SAMPLE_RATE;
        let n = (sr as usize) * 2; // 2.0 s

        // Voice: quiet [0.0..0.6s], loud 440 Hz tone [0.6..1.4s], quiet [1.4..2.0s].
        let mut voice = vec![0.0_f32; n];
        for i in (sr as usize * 6 / 10)..(sr as usize * 14 / 10) {
            let t = (i as f64) / (sr as f64);
            voice[i] = (0.60 * (TAU * 440.0 * t).sin()) as f32;
        }

        // Bed: steady 220 Hz stereo tone throughout.
        let mut bed_l = vec![0.0_f32; n];
        let mut bed_r = vec![0.0_f32; n];
        for i in 0..n {
            let t = (i as f64) / (sr as f64);
            let s = (0.50 * (TAU * 220.0 * t).sin()) as f32;
            bed_l[i] = s;
            bed_r[i] = s;
        }

        // Verify envelope curve directly first.
        let env = compute_sidechain_duck_envelope(&voice, sr, 0.20, 7.5);
        assert_eq!(env.len(), n);
        let quiet_gain_start = env[sr as usize * 2 / 10]; // t = 0.2s (quiet)
        let loud_gain_mid = env[sr as usize]; // t = 1.0s (middle of loud voice)
        let quiet_gain_end = env[sr as usize * 18 / 10]; // t = 1.8s (recovered)

        assert!(
            quiet_gain_start > 0.95,
            "expected near-unity bed gain before speech, got {quiet_gain_start}"
        );
        assert!(
            loud_gain_mid < 0.25,
            "expected ducked bed gain under loud voice near floor 0.20, got {loud_gain_mid}"
        );
        assert!(
            quiet_gain_end > 0.90,
            "expected bed gain to recover after speech, got {quiet_gain_end}"
        );

        // Now verify full end-to-end mix_audio_map with zero voice_gain so output == ducked bed!
        write_wav_stereo_16(&voice_path, sr, &voice, &voice).expect("write voice wav");
        write_wav_stereo_16(&bed_path, sr, &bed_l, &bed_r).expect("write bed wav");

        let spec = AudioMapSpec {
            sample_rate: sr,
            duration_sec: 2.0,
            voice_wav: Some(voice_path.to_string_lossy().into_owned()),
            bed_wav: Some(bed_path.to_string_lossy().into_owned()),
            voice_gain: 0.0, // isolate ducked bed in final WAV to measure attenuation directly
            bed_gain: 1.0,
            sfx_gain: 0.0,
            duck_floor: 0.20,
            duck_strength: 7.5,
            sfx: Vec::new(),
        };

        let stats = mix_audio_map(&spec, &out_path).expect("mix ducked bed");
        assert_eq!(stats.samples, n);
        assert!((stats.duration_sec - 2.0).abs() < 1e-6);
        assert!(stats.mean_db.is_finite() && stats.peak_db.is_finite());

        let (_, mix_l, _) = read_wav_stereo_f32(&out_path).expect("read mixed wav");
        let rms_slice = |s: &[f32]| -> f64 {
            let sum: f64 = s.iter().map(|&v| (v as f64) * (v as f64)).sum();
            (sum / (s.len() as f64)).sqrt()
        };
        let quiet_rms = rms_slice(&mix_l[(sr as usize / 10)..(sr as usize * 4 / 10)]);
        let ducked_rms = rms_slice(&mix_l[(sr as usize * 8 / 10)..(sr as usize * 12 / 10)]);
        assert!(
            ducked_rms < quiet_rms * 0.30,
            "expected bed RMS to drop >10 dB under loud voice: quiet={quiet_rms:.4}, ducked={ducked_rms:.4}"
        );

        let _ = std::fs::remove_file(&voice_path);
        let _ = std::fs::remove_file(&bed_path);
        let _ = std::fs::remove_file(&out_path);
    }

    #[test]
    fn mix_audio_map_pure_sfx_panning_and_peak_limiter() {
        let out_path = test_temp_path("pure_sfx_pan");
        let spec = AudioMapSpec {
            sample_rate: DEFAULT_SAMPLE_RATE,
            duration_sec: 1.2,
            voice_wav: None,
            bed_wav: None,
            voice_gain: 0.96,
            bed_gain: 0.22,
            sfx_gain: 2.5, // intentionally hot to trigger 0.95 peak limiter
            duck_floor: 0.20,
            duck_strength: 7.5,
            sfx: vec![
                SfxEvent {
                    time_sec: 0.05,
                    kind: SfxKind::StampThud,
                    pan: -1.0, // hard left
                    gain: 2.0,
                },
                SfxEvent {
                    time_sec: 0.60,
                    kind: SfxKind::SonarPing { freq_hz: 880.0 },
                    pan: 1.0, // hard right
                    gain: 1.5,
                },
            ],
        };

        let stats = mix_audio_map(&spec, &out_path).expect("mix pure sfx");
        assert_eq!(stats.samples, 57_600);
        let ceiling_db = 20.0 * (PEAK_LIMITER_CEILING as f64).log10();
        assert!(
            stats.peak_db <= ceiling_db + 1e-3,
            "peak limiter did not clamp output: peak_db={} > ceiling_db={ceiling_db}",
            stats.peak_db
        );

        let (_, l, r) = read_wav_stereo_f32(&out_path).expect("read pure sfx wav");
        let sr = DEFAULT_SAMPLE_RATE as usize;
        let energy = |s: &[f32]| -> f64 { s.iter().map(|&v| (v as f64) * (v as f64)).sum() };

        // Left-panned thud in [0.05..0.35s] should live overwhelmingly in Left.
        let l_early = energy(&l[(sr / 20)..(sr * 35 / 100)]);
        let r_early = energy(&r[(sr / 20)..(sr * 35 / 100)]);
        assert!(
            l_early > r_early * 100.0 + 1e-3,
            "expected hard-left pan: l={l_early}, r={r_early}"
        );

        // Right-panned sonar in [0.60..1.00s] should live overwhelmingly in Right.
        let l_late = energy(&l[(sr * 60 / 100)..sr]);
        let r_late = energy(&r[(sr * 60 / 100)..sr]);
        assert!(
            r_late > l_late * 100.0 + 1e-3,
            "expected hard-right pan: l={l_late}, r={r_late}"
        );

        let _ = std::fs::remove_file(&out_path);
    }

    #[test]
    fn audio_map_spec_serde_roundtrip() {
        let spec = AudioMapSpec {
            duration_sec: 12.5,
            voice_wav: Some("voice.wav".to_string()),
            bed_wav: Some("bed.wav".to_string()),
            sfx: vec![
                SfxEvent {
                    time_sec: 1.0,
                    kind: SfxKind::PaperSwish,
                    pan: -0.2,
                    gain: 0.85,
                },
                SfxEvent {
                    time_sec: 2.5,
                    kind: SfxKind::Chime {
                        freq_hz: 784.0,
                        dur_s: 0.45,
                    },
                    pan: 0.1,
                    gain: 1.0,
                },
                SfxEvent {
                    time_sec: 4.0,
                    kind: SfxKind::BitCascade { pitch_mul: 1.15 },
                    pan: 0.0,
                    gain: 0.9,
                },
            ],
            ..AudioMapSpec::default()
        };

        let json = serde_json::to_string(&spec).expect("serialize AudioMapSpec");
        let parsed: AudioMapSpec = serde_json::from_str(&json).expect("deserialize AudioMapSpec");
        assert_eq!(spec, parsed);
    }
}
