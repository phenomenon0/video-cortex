//! Pure-Rust zero-dependency 48 kHz stereo audio mixer, PCM 16-bit WAV I/O,
//! smoothed RMS sidechain ducking, and deterministic procedural Foley SFX.

use crate::assets::AssetLibrary;
use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use std::f64::consts::{FRAC_1_SQRT_2, PI, TAU};
use std::fs::File;
use std::io::{BufWriter, Write};
use std::path::Path;

/// Standard mastering sample rate (48 kHz).
pub const DEFAULT_SAMPLE_RATE: u32 = 48_000;

/// Soft peak limiter ceiling (~-1.1 dBFS, leaves EBU R128 / AAC true-peak headroom).
pub const PEAK_LIMITER_CEILING: f32 = 0.88;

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

/// Material wave-speed & damping profiles for Kirchhoff modal metallic synthesis.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MetalMaterial {
    #[default]
    Steel,
    Brass,
    Aluminum,
    Iron,
}

fn default_metal_size() -> f32 {
    1.0
}
fn default_metal_hardness() -> f32 {
    0.75
}
fn default_metal_decay() -> f32 {
    0.65
}
fn default_coin_bounces() -> u32 {
    5
}
fn default_coin_freq() -> f32 {
    2450.0
}
fn default_door_weight() -> f32 {
    1.0
}
fn default_ratchet_clicks() -> u32 {
    8
}
fn default_ratchet_rate() -> f32 {
    16.0
}
fn default_ratchet_pitch() -> f32 {
    1450.0
}
fn default_whoosh_dur() -> f32 {
    0.36
}
fn default_whoosh_pitch() -> f32 {
    680.0
}
fn default_engine_dur() -> f32 {
    1.8
}
fn default_engine_start_rpm() -> f32 {
    1200.0
}
fn default_engine_peak_rpm() -> f32 {
    6400.0
}
fn default_engine_end_rpm() -> f32 {
    2200.0
}
fn default_engine_cyl() -> u32 {
    12
}
fn default_riser_dur() -> f32 {
    1.8
}
fn default_riser_start_hz() -> f32 {
    90.0
}
fn default_riser_end_hz() -> f32 {
    980.0
}
fn default_subdrop_start_hz() -> f32 {
    84.0
}
fn default_subdrop_end_hz() -> f32 {
    27.0
}
fn default_subdrop_dur() -> f32 {
    0.85
}
fn default_paper_stiffness() -> f32 {
    0.7
}
fn default_spark_dur() -> f32 {
    0.65
}
fn default_spark_density() -> f32 {
    38.0
}

/// Procedural Foley, modal physical-modeling, and harmonic sound-effect families.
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
    /// Physical Kirchhoff plate/bar modal bank for steel impacts, tools, and chassis clanks.
    MetallicImpact {
        #[serde(default)]
        material: MetalMaterial,
        #[serde(default = "default_metal_size")]
        size: f32,
        #[serde(default = "default_metal_hardness")]
        hardness: f32,
        #[serde(default = "default_metal_decay")]
        decay_s: f32,
    },
    /// Multi-bounce physical metallic coin drop with restitution schedule and high-Q coin modes.
    CoinDrop {
        #[serde(default = "default_coin_bounces")]
        bounces: u32,
        #[serde(default = "default_coin_freq")]
        base_freq_hz: f32,
    },
    /// Heavy sliding steel factory door slam (rail scrape + sub-bass impact + modal latch rattle).
    DoorSlam {
        #[serde(default = "default_door_weight")]
        weight: f32,
    },
    /// Mechanical ratchet / wrench disassembly impulse burst.
    MechanicalRatchet {
        #[serde(default = "default_ratchet_clicks")]
        clicks: u32,
        #[serde(default = "default_ratchet_rate")]
        rate_hz: f32,
        #[serde(default = "default_ratchet_pitch")]
        pitch_hz: f32,
    },
    /// Doppler-swept camera whip-pan air whoosh with optional stereo trajectory.
    WhipWhoosh {
        #[serde(default = "default_whoosh_dur")]
        dur_s: f32,
        #[serde(default)]
        pan_start: f32,
        #[serde(default)]
        pan_end: f32,
        #[serde(default = "default_whoosh_pitch")]
        pitch_hz: f32,
    },
    /// Multi-cylinder combustion engine rev with harmonic exhaust resonator.
    EngineRev {
        #[serde(default = "default_engine_dur")]
        dur_s: f32,
        #[serde(default = "default_engine_start_rpm")]
        start_rpm: f32,
        #[serde(default = "default_engine_peak_rpm")]
        peak_rpm: f32,
        #[serde(default = "default_engine_end_rpm")]
        end_rpm: f32,
        #[serde(default = "default_engine_cyl")]
        cylinders: u32,
    },
    /// Swelling documentary tension riser (harmonic cluster + filtered air + sub pulse).
    TensionRiser {
        #[serde(default = "default_riser_dur")]
        dur_s: f32,
        #[serde(default = "default_riser_start_hz")]
        start_hz: f32,
        #[serde(default = "default_riser_end_hz")]
        end_hz: f32,
    },
    /// Punchy cinema sub-bass impact drop (`84 Hz -> 27 Hz`) with click transient.
    SubDrop {
        #[serde(default = "default_subdrop_start_hz")]
        start_hz: f32,
        #[serde(default = "default_subdrop_end_hz")]
        end_hz: f32,
        #[serde(default = "default_subdrop_dur")]
        dur_s: f32,
    },
    /// Crisp physical paper card / price tag snap & parchment flick.
    PaperSnap {
        #[serde(default = "default_paper_stiffness")]
        stiffness: f32,
    },
    /// Stochastic metallic spark / friction arc crackle burst.
    SparkCrackle {
        #[serde(default = "default_spark_dur")]
        dur_s: f32,
        #[serde(default = "default_spark_density")]
        density: f32,
    },
}

/// Acoustic voice-character processing profile for multi-speaker documentaries.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VoiceProfile {
    #[default]
    Clean,
    NarratorWarm,
    RoomDialogue,
    ArchivalRadio,
    Phone,
}

/// Fade curve law for music stems, voice tracks, and editorial crossfades.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FadeCurve {
    /// Constant-power `sin(t*pi/2)` / `cos(t*pi/2)` law — avoids the -3 dB midpoint dip of linear fades.
    #[default]
    EqualPower,
    /// Smooth raised-cosine S-curve (`0.5 - 0.5*cos(t*pi)`).
    SCurve,
    /// Legacy linear ramp.
    Linear,
}

impl FadeCurve {
    #[inline]
    pub fn eval_in(self, t: f32) -> f32 {
        let u = t.clamp(0.0, 1.0);
        match self {
            Self::EqualPower => (u * std::f32::consts::FRAC_PI_2).sin(),
            Self::SCurve => 0.5 - 0.5 * (u * std::f32::consts::PI).cos(),
            Self::Linear => u,
        }
    }

    #[inline]
    pub fn eval_out(self, t: f32) -> f32 {
        let u = t.clamp(0.0, 1.0);
        match self {
            Self::EqualPower => (u * std::f32::consts::FRAC_PI_2).cos(),
            Self::SCurve => 0.5 + 0.5 * (u * std::f32::consts::PI).cos(),
            Self::Linear => 1.0 - u,
        }
    }
}

/// Resonant 2-pole State Variable Filter sweep applied across a scene transition boundary.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum FilterSweepKind {
    #[default]
    None,
    /// Muffled low-pass (`420 Hz`) sweeping open to full spectrum (`18 kHz`) on scene reveal.
    LowPassOpen,
    /// Full spectrum (`18 kHz`) sweeping down into muffled low-pass (`420 Hz`) heading into a cut.
    LowPassClose,
    /// Thin high-pass (`2.4 kHz`) sweeping down to full bass (`35 Hz`) on dramatic drop-in.
    HighPassOpen,
    /// Full bass (`35 Hz`) sweeping up into airy high-pass (`2.4 kHz`) exiting a scene.
    HighPassClose,
}

impl FilterSweepKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::LowPassOpen => "low_pass_open",
            Self::LowPassClose => "low_pass_close",
            Self::HighPassOpen => "high_pass_open",
            Self::HighPassClose => "high_pass_close",
        }
    }
}

fn default_sweep_dur() -> f64 {
    0.75
}

fn default_sweep_res() -> f32 {
    0.35
}

fn default_rev_reverb_dur() -> f64 {
    0.65
}

fn default_rev_reverb_gain() -> f32 {
    0.65
}

fn default_tape_stop_dur() -> f64 {
    0.42
}

/// Declarative cinema audio transition specification attached to a scene boundary (`FilmSceneEntry`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AudioTransitionSpec {
    #[serde(default)]
    pub curve: FadeCurve,
    /// Editorial J-cut lead (seconds): incoming voice/ambience enters BEFORE the visual cut.
    #[serde(default)]
    pub j_cut_sec: f64,
    /// Editorial L-cut lag (seconds): outgoing voice/ambience lingers AFTER the visual cut.
    #[serde(default)]
    pub l_cut_sec: f64,
    #[serde(default)]
    pub filter_sweep: FilterSweepKind,
    #[serde(default = "default_sweep_dur")]
    pub sweep_dur_sec: f64,
    #[serde(default = "default_sweep_res")]
    pub sweep_resonance: f32,
    /// Synthesize a time-reversed Schroeder reverb pre-swell peaking on the exact visual cut frame.
    #[serde(default)]
    pub reverse_reverb: bool,
    #[serde(default = "default_rev_reverb_dur")]
    pub reverse_reverb_dur_sec: f64,
    #[serde(default = "default_rev_reverb_gain")]
    pub reverse_reverb_gain: f32,
    /// Apply a variable-rate analog tape spin-down (`1.0x -> 0.06x`) into the cut.
    #[serde(default)]
    pub tape_stop: bool,
    #[serde(default = "default_tape_stop_dur")]
    pub tape_stop_dur_sec: f64,
    /// Override automatic A/V Foley coupling (`Some(true)` forces it, `Some(false)` mutes it).
    #[serde(default)]
    pub auto_sfx: Option<bool>,
}

impl Default for AudioTransitionSpec {
    fn default() -> Self {
        Self {
            curve: FadeCurve::EqualPower,
            j_cut_sec: 0.0,
            l_cut_sec: 0.0,
            filter_sweep: FilterSweepKind::None,
            sweep_dur_sec: default_sweep_dur(),
            sweep_resonance: default_sweep_res(),
            reverse_reverb: false,
            reverse_reverb_dur_sec: default_rev_reverb_dur(),
            reverse_reverb_gain: default_rev_reverb_gain(),
            tape_stop: false,
            tape_stop_dur_sec: default_tape_stop_dur(),
            auto_sfx: None,
        }
    }
}

/// Timed audio-transition DSP cue compiled from scene boundaries onto the master audio timeline.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AudioTransitionEvent {
    pub cut_time_sec: f64,
    pub spec: AudioTransitionSpec,
}

/// Timed individual character/narrator voice stem (e.g. from `fish-s2-cuda --batch` voice cloning).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VoiceTrackSpec {
    pub wav: String,
    #[serde(default)]
    pub start_sec: f64,
    #[serde(default = "default_one_f32")]
    pub gain: f32,
    #[serde(default)]
    pub pan: f32,
    #[serde(default)]
    pub speaker: Option<String>,
    #[serde(default)]
    pub profile: VoiceProfile,
    #[serde(default)]
    pub fade_in_sec: f64,
    #[serde(default)]
    pub fade_out_sec: f64,
    #[serde(default)]
    pub fade_curve: FadeCurve,
}

/// Timed stereo music/score stem with fade envelopes, optional looping, and per-stem ducking weight.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MusicStemSpec {
    pub wav: String,
    #[serde(default)]
    pub start_sec: f64,
    #[serde(default)]
    pub duration_sec: Option<f64>,
    #[serde(default = "default_bed_gain")]
    pub gain: f32,
    #[serde(default)]
    pub fade_in_sec: f64,
    #[serde(default)]
    pub fade_out_sec: f64,
    #[serde(default)]
    pub fade_curve: FadeCurve,
    #[serde(default)]
    pub loop_stem: bool,
    /// Ducking sensitivity in `[0.0, 1.0]` (`1.0` = full sidechain duck under narration, `0.0` = punch through).
    #[serde(default = "default_one_f32")]
    pub duck_weight: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ScoreMood {
    #[default]
    TenseDocumentary,
    WarmArchival,
    MechanicalDrive,
    MinimalPulse,
}

fn default_score_bpm() -> f32 {
    108.0
}
fn default_score_root_hz() -> f32 {
    73.42 // D2
}
fn default_score_gain() -> f32 {
    0.26
}

/// Optional pure-Rust procedural documentary underscore generator (cello/bass drone + rhythmic drive).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ProceduralScoreSpec {
    #[serde(default)]
    pub mood: ScoreMood,
    #[serde(default = "default_score_bpm")]
    pub bpm: f32,
    #[serde(default = "default_score_root_hz")]
    pub root_hz: f32,
    #[serde(default = "default_score_gain")]
    pub gain: f32,
    #[serde(default = "default_one_f32")]
    pub duck_weight: f32,
    #[serde(default)]
    pub accent_times_sec: Vec<f64>,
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
    /// Optional multi-speaker timed voice tracks (summed with `voice_wav` into the master voice bus).
    #[serde(default)]
    pub voice_tracks: Vec<VoiceTrackSpec>,
    /// Optional timed music/score stems with independent fades and ducking weights.
    #[serde(default)]
    pub music_stems: Vec<MusicStemSpec>,
    /// Optional pure-Rust procedural documentary score bed (no external music WAV required).
    #[serde(default)]
    pub procedural_score: Option<ProceduralScoreSpec>,
    /// Schroeder algorithmic stereo room reverb wet mix `[0.0, 0.5]` applied to SFX bus.
    #[serde(default)]
    pub reverb_mix: f32,
    /// When true, automatically synthesize matching stereo-panned Foley SFX at every non-Cut scene transition.
    #[serde(default)]
    pub auto_transition_sfx: bool,
    /// Timed cinema audio transition DSP cues (filter sweeps, reverse-reverb pre-swells, tape stops).
    #[serde(default)]
    pub audio_transitions: Vec<AudioTransitionEvent>,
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
            voice_tracks: Vec::new(),
            music_stems: Vec::new(),
            procedural_score: None,
            reverb_mix: 0.0,
            auto_transition_sfx: false,
            audio_transitions: Vec::new(),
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

/// Decode PCM 16-bit or 32-bit float WAV bytes into a mono `f32` vector in `[-1.0, 1.0]`.
pub fn read_wav_mono_bytes(bytes: &[u8], label: &str) -> Result<(u32, Vec<f32>)> {
    let wav = parse_wav_bytes(bytes)
        .with_context(|| format!("Failed parsing WAV bytes `{label}`"))?;
    let ch = wav.fmt.channels as usize;
    let bytes_per_sample = (wav.fmt.bits_per_sample / 8) as usize;
    let frame_stride = ch * bytes_per_sample;
    if frame_stride == 0 {
        bail!("Invalid WAV frame stride 0 in `{label}`");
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

/// Read a PCM 16-bit (or 32-bit float) WAV file into a mono `f32` vector in `[-1.0, 1.0]`.
///
/// Multi-channel inputs are averaged down to mono. Returns `(sample_rate, samples)`.
pub fn read_wav_mono_f32(path: &Path) -> Result<(u32, Vec<f32>)> {
    let bytes = std::fs::read(path)
        .with_context(|| format!("Failed reading WAV file {}", path.display()))?;
    read_wav_mono_bytes(&bytes, &path.display().to_string())
}

/// Decode PCM 16-bit or 32-bit float WAV bytes into separate stereo `(left, right)` `f32` buffers.
pub fn read_wav_stereo_bytes(bytes: &[u8], label: &str) -> Result<(u32, Vec<f32>, Vec<f32>)> {
    let wav = parse_wav_bytes(bytes)
        .with_context(|| format!("Failed parsing WAV bytes `{label}`"))?;
    let ch = wav.fmt.channels as usize;
    let bytes_per_sample = (wav.fmt.bits_per_sample / 8) as usize;
    let frame_stride = ch * bytes_per_sample;
    if frame_stride == 0 {
        bail!("Invalid WAV frame stride 0 in `{label}`");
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

/// Read a PCM 16-bit (or 32-bit float) WAV file into separate stereo `(left, right)` `f32` buffers.
///
/// Mono inputs are duplicated into both channels; multi-channel inputs take channels `0` and `1`.
/// Returns `(sample_rate, left, right)`.
pub fn read_wav_stereo_f32(path: &Path) -> Result<(u32, Vec<f32>, Vec<f32>)> {
    let bytes = std::fs::read(path)
        .with_context(|| format!("Failed reading WAV file {}", path.display()))?;
    read_wav_stereo_bytes(&bytes, &path.display().to_string())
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
        SfxKind::MetallicImpact { decay_s, .. } => (decay_s as f64).clamp(0.08, 4.0) * 1.45,
        SfxKind::CoinDrop { bounces, .. } => 0.22 + (bounces.clamp(1, 12) as f64) * 0.14,
        SfxKind::DoorSlam { .. } => 0.92,
        SfxKind::MechanicalRatchet { clicks, rate_hz, .. } => {
            ((clicks.clamp(1, 32) as f64) / (rate_hz.clamp(2.0, 40.0) as f64)) + 0.14
        }
        SfxKind::WhipWhoosh { dur_s, .. } => (dur_s as f64).clamp(0.10, 3.0),
        SfxKind::EngineRev { dur_s, .. } => (dur_s as f64).clamp(0.30, 8.0),
        SfxKind::TensionRiser { dur_s, .. } => (dur_s as f64).clamp(0.30, 10.0),
        SfxKind::SubDrop { dur_s, .. } => (dur_s as f64).clamp(0.18, 4.0),
        SfxKind::PaperSnap { .. } => 0.18,
        SfxKind::SparkCrackle { dur_s, .. } => (dur_s as f64).clamp(0.10, 5.0),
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
        SfxKind::MetallicImpact {
            material,
            size,
            hardness,
            decay_s,
        } => {
            let sz = size.clamp(0.15, 5.0) as f64;
            let hard = hardness.clamp(0.1, 1.0) as f64;
            let dec = (decay_s as f64).clamp(0.08, 4.0);
            let (base_f, damp_scale) = match material {
                MetalMaterial::Steel => (460.0 / sz, 1.0),
                MetalMaterial::Brass => (360.0 / sz, 0.72),
                MetalMaterial::Aluminum => (620.0 / sz, 1.15),
                MetalMaterial::Iron => (295.0 / sz, 1.45),
            };
            // Kirchhoff plate / free-bar inharmonic modal eigenfrequency ratios
            const MODES: [(f64, f64, f64); 10] = [
                (1.000, 1.00, 1.0),
                (1.588, 0.76, 1.25),
                (2.136, 0.62, 1.55),
                (2.756, 0.54, 1.90),
                (3.412, 0.44, 2.35),
                (4.198, 0.36, 2.85),
                (5.404, 0.28, 3.55),
                (6.812, 0.22, 4.30),
                (8.390, 0.16, 5.20),
                (10.14, 0.11, 6.40),
            ];
            let mut strike = vec![0.0_f32; n];
            for s in &mut strike {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut strike, 450.0, 2200.0 + hard * 5200.0, sr);

            let mut out = vec![0.0_f32; n];
            let phases: [f64; 10] = std::array::from_fn(|_| (rng.next_f32() as f64) * TAU);
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let mut modal = 0.0_f64;
                for (m_idx, &(ratio, amp, decay_mul)) in MODES.iter().enumerate() {
                    let freq = base_f * ratio;
                    if freq >= sr * 0.44 {
                        continue;
                    }
                    let tau_m = (dec / (decay_mul * damp_scale)).max(0.008);
                    let high_tilt = (1.0 - (1.0 - hard) * (m_idx as f64 / 11.0)).max(0.15);
                    modal += amp * high_tilt * (TAU * freq * t + phases[m_idx]).sin() * (-t / tau_m).exp();
                }
                let imp = (strike[i] as f64) * (-t / (0.006 + (1.0 - hard) * 0.014)).exp() * (0.45 + 0.45 * hard);
                let thud = (TAU * (base_f * 0.36).clamp(48.0, 140.0) * t).sin() * (-t / 0.045).exp() * 0.35;
                *sample = ((0.22 * modal + 0.36 * imp + thud) * smoothstep(t / 0.0015)) as f32;
            }
            out
        }
        SfxKind::CoinDrop {
            bounces,
            base_freq_hz,
        } => {
            let nb = bounces.clamp(1, 12) as usize;
            let f0 = (base_freq_hz as f64).clamp(600.0, 6500.0);
            const COIN_MODES: [(f64, f64); 5] = [
                (1.000, 1.00),
                (2.756, 0.72),
                (5.404, 0.48),
                (8.933, 0.28),
                (13.34, 0.14),
            ];
            let mut out = vec![0.0_f32; n];
            let mut t_bounce = 0.0_f64;
            let mut dt = 0.145_f64;
            let mut amp = 1.0_f64;
            for b in 0..nb {
                let s0 = (t_bounce * sr).round() as usize;
                let ring_len = ((0.18 * sr) as usize).min(n.saturating_sub(s0));
                let detune = 1.0 + (rng.uniform(-0.008, 0.008) as f64);
                for j in 0..ring_len {
                    let t = (j as f64) / sr;
                    let mut sig = 0.0_f64;
                    for &(ratio, m_amp) in &COIN_MODES {
                        let f = f0 * ratio * detune;
                        if f < sr * 0.45 {
                            sig += m_amp * (TAU * f * t).sin() * (-t / (0.095 / ratio.sqrt())).exp();
                        }
                    }
                    let click = (rng.next_normal() as f64) * (-t / 0.0018).exp() * 0.45;
                    out[s0 + j] += ((0.18 * sig + 0.22 * click) * amp * smoothstep(t / 0.0008)) as f32;
                }
                t_bounce += dt;
                dt *= 0.61;
                amp *= 0.72;
                let _ = b;
            }
            out
        }
        SfxKind::DoorSlam { weight } => {
            let w = weight.clamp(0.3, 2.5) as f64;
            let mut scrape = vec![0.0_f32; n];
            let mut bang_noise = vec![0.0_f32; n];
            for i in 0..n {
                scrape[i] = rng.next_normal();
                bang_noise[i] = rng.next_normal();
            }
            apply_bandpass_in_place(&mut scrape, 320.0, 2100.0, sr);
            apply_bandpass_in_place(&mut bang_noise, 90.0, 1800.0, sr);

            let impact_t = 0.18_f64;
            let mut out = vec![0.0_f32; n];
            let mut sub_phase = 0.0_f64;
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                // Stage 1: Heavy steel rail slide approaching impact
                let slide_env = if t < impact_t {
                    smoothstep(t / 0.05) * (0.35 + 0.65 * (t / impact_t))
                } else {
                    (-(t - impact_t) / 0.025).exp() * 0.35
                };
                let slide = (scrape[i] as f64) * slide_env * 0.16;

                // Stage 2: Slam sub-bass cabinet resonance + latch modal clang + frame rattle
                let mut slam = 0.0_f64;
                if t >= impact_t {
                    let ti = t - impact_t;
                    let sub_f = (92.0 / w.sqrt()) * (-ti * 16.0).exp() + (38.0 / w.powf(0.25));
                    sub_phase += TAU * sub_f / sr;
                    let sub_body = sub_phase.sin() * (-ti / (0.14 * w.sqrt())).exp() * 0.62;
                    let latch = (0.55 * (TAU * 310.0 * ti).sin() * (-ti / 0.11).exp()
                        + 0.42 * (TAU * 517.0 * ti).sin() * (-ti / 0.085).exp()
                        + 0.30 * (TAU * 843.0 * ti).sin() * (-ti / 0.06).exp()
                        + 0.18 * (TAU * 1390.0 * ti).sin() * (-ti / 0.04).exp())
                        * 0.24;
                    let rattle = if ti > 0.055 {
                        let tr = ti - 0.055;
                        (TAU * 430.0 * tr).sin() * (-tr / 0.09).exp() * (TAU * 28.0 * tr).sin().abs() * 0.14
                    } else {
                        0.0
                    };
                    let crack = (bang_noise[i] as f64) * (-ti / 0.032).exp() * 0.52;
                    slam = (sub_body + latch + rattle + crack) * smoothstep(ti / 0.0012);
                }
                *sample = (slide + slam).clamp(-1.2, 1.2) as f32;
            }
            out
        }
        SfxKind::MechanicalRatchet {
            clicks,
            rate_hz,
            pitch_hz,
        } => {
            let nc = clicks.clamp(1, 32) as usize;
            let rate = (rate_hz as f64).clamp(2.0, 40.0);
            let f0 = (pitch_hz as f64).clamp(350.0, 5000.0);
            let mut out = vec![0.0_f32; n];
            for c in 0..nc {
                let jitter = (rng.uniform(-0.004, 0.004) as f64).max(-0.5 / rate);
                let t0 = ((c as f64) / rate + jitter).max(0.0);
                let s0 = (t0 * sr).round() as usize;
                let len = ((0.045 * sr) as usize).min(n.saturating_sub(s0));
                let pf = f0 * (0.94 + 0.12 * (c as f64 / nc.max(1) as f64));
                for j in 0..len {
                    let t = (j as f64) / sr;
                    let ring = (TAU * pf * t).sin() * (-t / 0.009).exp()
                        + 0.6 * (TAU * pf * 2.31 * t).sin() * (-t / 0.005).exp();
                    let snap = (rng.next_normal() as f64) * (-t / 0.0016).exp();
                    out[s0 + j] += (0.22 * ring + 0.28 * snap) as f32;
                }
            }
            out
        }
        SfxKind::WhipWhoosh {
            dur_s,
            pitch_hz,
            ..
        } => {
            let dur = (dur_s as f64).clamp(0.10, 3.0);
            let f_peak = (pitch_hz as f64).clamp(180.0, 3500.0);
            let mut raw = vec![0.0_f32; n];
            for s in &mut raw {
                *s = rng.next_normal();
            }
            // Time-varying resonant Doppler sweep via dynamic 1-pole + biquad approximation
            let mut out = vec![0.0_f32; n];
            let mut lp_state = 0.0_f64;
            let mut hp_state = 0.0_f64;
            let mut sub_phase = 0.0_f64;
            for i in 0..n {
                let t = (i as f64) / sr;
                let u = (t / dur).clamp(0.0, 1.0);
                let env = (PI * u).sin().powf(1.65);
                let doppler = 0.38 + 0.62 * (PI * u).sin();
                let fc = (f_peak * doppler).clamp(120.0, sr * 0.4);
                let alpha = (TAU * fc / sr).clamp(0.01, 0.85);
                let x = raw[i] as f64;
                lp_state += alpha * (x - lp_state);
                hp_state += (alpha * 0.25) * (lp_state - hp_state);
                let air = lp_state - hp_state;
                sub_phase += TAU * (75.0 + 95.0 * doppler) / sr;
                let body = sub_phase.sin() * env * 0.14;
                out[i] = (air * env * 0.62 + body) as f32;
            }
            out
        }
        SfxKind::EngineRev {
            dur_s,
            start_rpm,
            peak_rpm,
            end_rpm,
            cylinders,
        } => {
            let dur = (dur_s as f64).clamp(0.30, 8.0);
            let r0 = (start_rpm as f64).clamp(500.0, 12000.0);
            let rp = (peak_rpm as f64).clamp(900.0, 14000.0);
            let r1 = (end_rpm as f64).clamp(500.0, 12000.0);
            let cyl = cylinders.clamp(2, 16) as f64;
            let mut intake = vec![0.0_f32; n];
            for s in &mut intake {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut intake, 500.0, 3200.0, sr);

            let mut out = vec![0.0_f32; n];
            let mut phase = 0.0_f64;
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let u = (t / dur).clamp(0.0, 1.0);
                let rpm = if u < 0.42 {
                    let k = smoothstep(u / 0.42);
                    r0 + (rp - r0) * k
                } else {
                    let k = smoothstep((u - 0.42) / 0.58);
                    rp + (r1 - rp) * k
                };
                // 4-stroke engine firing fundamental: (RPM / 60) * (cylinders / 2)
                let fire_hz = (rpm / 60.0) * (cyl * 0.5);
                phase += TAU * fire_hz / sr;
                let env = smoothstep(u / 0.08) * smoothstep((1.0 - u) / 0.16);
                let load = ((rpm - r0) / (rp - r0).max(100.0)).clamp(0.0, 1.0);
                // Rich combustion pulse harmonics (1st, 0.5 sub-order, 2nd, 3rd, 4th)
                let comb = 0.42 * (phase * 0.5).sin()
                    + 0.65 * phase.sin()
                    + 0.48 * (phase * 2.0).sin()
                    + 0.30 * (phase * 3.0).sin()
                    + 0.18 * (phase * 4.0).sin();
                let sat = (comb * (1.2 + 0.9 * load)).tanh();
                let air = (intake[i] as f64) * (0.08 + 0.16 * load);
                *sample = ((0.38 * sat + air) * env) as f32;
            }
            out
        }
        SfxKind::TensionRiser {
            dur_s,
            start_hz,
            end_hz,
        } => {
            let dur = (dur_s as f64).clamp(0.30, 10.0);
            let f0 = (start_hz as f64).clamp(35.0, 2000.0);
            let f1 = (end_hz as f64).clamp(f0 + 20.0, 6000.0);
            let mut air = vec![0.0_f32; n];
            for s in &mut air {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut air, 400.0, 4800.0, sr);

            let mut out = vec![0.0_f32; n];
            let mut p1 = 0.0_f64;
            let mut p2 = 0.0_f64;
            let mut p3 = 0.0_f64;
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let u = (t / dur).clamp(0.0, 1.0);
                let sweep = f0 * (f1 / f0).powf(u * u);
                p1 += TAU * sweep / sr;
                p2 += TAU * (sweep * 1.498) / sr; // tense fifth
                p3 += TAU * (sweep * 0.502) / sr; // detuned sub octave
                let env = u.powf(1.85) * smoothstep((1.0 - u) / 0.04);
                let tone = 0.45 * p1.sin() + 0.32 * p2.sin() + 0.38 * p3.sin();
                let pulse = 0.75 + 0.25 * (TAU * (2.0 + 9.0 * u * u) * t).sin();
                let hiss = (air[i] as f64) * u.powf(2.2) * 0.28;
                *sample = ((0.30 * tone * pulse + hiss) * env) as f32;
            }
            out
        }
        SfxKind::SubDrop {
            start_hz,
            end_hz,
            dur_s,
        } => {
            let dur = (dur_s as f64).clamp(0.18, 4.0);
            let f0 = (start_hz as f64).clamp(40.0, 220.0);
            let f1 = (end_hz as f64).clamp(18.0, f0);
            let mut out = vec![0.0_f32; n];
            let mut phase = 0.0_f64;
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let u = (t / dur).clamp(0.0, 1.0);
                let freq = f1 + (f0 - f1) * (-u * 5.2).exp();
                phase += TAU * freq / sr;
                let env = smoothstep(t / 0.004) * (-t / (dur * 0.42)).exp();
                let click = (rng.next_normal() as f64) * (-t / 0.008).exp() * 0.32;
                *sample = ((0.76 * phase.sin() + 0.14 * (phase * 2.0).sin()) * env + click) as f32;
            }
            out
        }
        SfxKind::PaperSnap { stiffness } => {
            let st = stiffness.clamp(0.1, 1.5) as f64;
            let mut raw = vec![0.0_f32; n];
            for s in &mut raw {
                *s = rng.next_normal();
            }
            apply_bandpass_in_place(&mut raw, 1100.0, 6200.0, sr);
            let mut out = vec![0.0_f32; n];
            for (i, sample) in out.iter_mut().enumerate() {
                let t = (i as f64) / sr;
                let slap = (raw[i] as f64) * (-t / (0.012 / st.sqrt())).exp() * 0.68;
                let body = (TAU * (240.0 * st) * t).sin() * (-t / 0.018).exp() * 0.24;
                let flutter = (raw[i] as f64) * smoothstep(t / 0.025) * (-t / 0.065).exp() * 0.16;
                *sample = ((slap + body + flutter) * smoothstep(t / 0.0008)) as f32;
            }
            out
        }
        SfxKind::SparkCrackle { dur_s, density } => {
            let dur = (dur_s as f64).clamp(0.10, 5.0);
            let count = ((dur * (density as f64).clamp(4.0, 140.0)).round() as usize).max(3);
            let mut out = vec![0.0_f32; n];
            for _ in 0..count {
                let s0 = ((rng.next_f32() as f64) * (n.saturating_sub(1) as f64)) as usize;
                let amp = rng.uniform(0.18, 0.72) as f64;
                let freq = rng.uniform(2200.0, 8600.0) as f64;
                let len = ((0.014 * sr) as usize).min(n.saturating_sub(s0));
                for j in 0..len {
                    let t = (j as f64) / sr;
                    let z = ((TAU * freq * t).sin() * 0.55 + (rng.next_normal() as f64) * 0.45)
                        * (-t / 0.0022).exp();
                    out[s0 + j] += (z * amp * 0.42) as f32;
                }
            }
            out
        }
    }
}

/// Apply acoustic voice-character EQ/coloration (`NarratorWarm`, `RoomDialogue`, `ArchivalRadio`, `Phone`).
fn apply_voice_profile(samples: &mut [f32], profile: VoiceProfile, sample_rate: f64) {
    match profile {
        VoiceProfile::Clean => {}
        VoiceProfile::NarratorWarm => {
            // Sub-rumble cut + gentle warmth
            let mut hp = Biquad::highpass_butterworth(85.0, sample_rate);
            let mut lp_warm = Biquad::lowpass_butterworth(220.0, sample_rate);
            for s in samples.iter_mut() {
                let clean = hp.process(*s as f64);
                let low = lp_warm.process(clean);
                *s = (clean + low * 0.16) as f32;
            }
        }
        VoiceProfile::RoomDialogue => {
            // Slightly tighter bandwidth + 3 short room early reflections so character voice feels in-scene
            apply_bandpass_in_place(samples, 130.0, 6800.0, sample_rate);
            let orig = samples.to_vec();
            let taps = [
                ((0.009 * sample_rate) as usize, 0.16_f32),
                ((0.019 * sample_rate) as usize, 0.11_f32),
                ((0.031 * sample_rate) as usize, 0.07_f32),
            ];
            for (delay, gain) in taps {
                if delay < samples.len() {
                    for i in delay..samples.len() {
                        samples[i] += orig[i - delay] * gain;
                    }
                }
            }
        }
        VoiceProfile::ArchivalRadio => {
            apply_bandpass_in_place(samples, 360.0, 3200.0, sample_rate);
            for s in samples.iter_mut() {
                *s = (*s * 1.45).tanh() * 0.82;
            }
        }
        VoiceProfile::Phone => {
            apply_bandpass_in_place(samples, 420.0, 2900.0, sample_rate);
            for s in samples.iter_mut() {
                *s = (*s * 1.3).tanh() * 0.86;
            }
        }
    }
}

/// Pure-Rust Schroeder stereo algorithmic room reverb (4 parallel damped combs + 2 series allpasses).
fn apply_stereo_room_reverb(left: &mut [f32], right: &mut [f32], sample_rate: u32, wet: f32) {
    let w = wet.clamp(0.0, 0.55);
    if w <= 1e-4 || left.len() != right.len() || left.is_empty() {
        return;
    }
    let scale = (sample_rate as f64) / 48_000.0;
    let process_channel = |input: &[f32], offset: usize| -> Vec<f32> {
        let comb_lens = [1557, 1617, 1491, 1422]
            .map(|d| (((d + offset) as f64) * scale).round().max(32.0) as usize);
        let comb_fb = [0.76_f32, 0.74, 0.72, 0.70];
        let mut wet_sum = vec![0.0_f32; input.len()];
        for (&len, &fb) in comb_lens.iter().zip(comb_fb.iter()) {
            let mut buf = vec![0.0_f32; len];
            let mut idx = 0usize;
            let mut damp = 0.0_f32;
            for (i, &x) in input.iter().enumerate() {
                let y = buf[idx];
                damp = y * 0.72 + damp * 0.28;
                buf[idx] = x + damp * fb;
                idx = (idx + 1) % len;
                wet_sum[i] += y * 0.25;
            }
        }
        for &ap_base in &[225usize, 556usize] {
            let len = (((ap_base + offset / 2) as f64) * scale).round().max(16.0) as usize;
            let mut buf = vec![0.0_f32; len];
            let mut idx = 0usize;
            for s in &mut wet_sum {
                let delayed = buf[idx];
                let x = *s;
                buf[idx] = x + delayed * 0.5;
                *s = delayed - x * 0.5;
                idx = (idx + 1) % len;
            }
        }
        wet_sum
    };

    let rev_l = process_channel(left, 0);
    let rev_r = process_channel(right, 23);
    for i in 0..left.len() {
        left[i] = left[i] * (1.0 - w * 0.25) + rev_l[i] * w;
        right[i] = right[i] * (1.0 - w * 0.25) + rev_r[i] * w;
    }
}

/// Synthesize a pure-Rust stereo documentary underscore bed (warm bowed bass/cello drone + rhythmic drive).
pub fn synthesize_procedural_score(
    spec: &ProceduralScoreSpec,
    sample_rate: u32,
    samples: usize,
) -> (Vec<f32>, Vec<f32>) {
    let sr = sample_rate.max(8_000) as f64;
    let bpm = (spec.bpm as f64).clamp(50.0, 180.0);
    let beat_s = 60.0 / bpm;
    let root = (spec.root_hz as f64).clamp(40.0, 220.0);

    let (chord_ratios, pulse_amt) = match spec.mood {
        ScoreMood::TenseDocumentary => ([1.0, 1.1892, 1.4983, 2.0], 0.45), // minor triad + octave
        ScoreMood::WarmArchival => ([1.0, 1.2599, 1.4983, 1.8877], 0.22),    // warm major 7
        ScoreMood::MechanicalDrive => ([1.0, 1.4983, 2.0, 2.2449], 0.68),    // open fifths + tension
        ScoreMood::MinimalPulse => ([1.0, 1.4983, 2.0, 3.0], 0.32),
    };

    let mut left = vec![0.0_f32; samples];
    let mut right = vec![0.0_f32; samples];
    let dur_s = (samples as f64) / sr;
    let mut rng = XorShift64::new(9091);

    for i in 0..samples {
        let t = (i as f64) / sr;
        let master_env = smoothstep(t / 0.35) * smoothstep((dur_s - t) / 0.45);
        // Subtle 4-bar chord breathing swell
        let bar_lfo = 0.72 + 0.28 * (TAU * t / (beat_s * 8.0)).sin();
        let mut sl = 0.0_f64;
        let mut sr_val = 0.0_f64;

        for (idx, &ratio) in chord_ratios.iter().enumerate() {
            let f = root * ratio;
            let detune = 1.0 + (idx as f64 - 1.5) * 0.0022;
            let w_amp = match idx {
                0 => 0.34,
                1 => 0.16,
                2 => 0.19,
                _ => 0.10,
            };
            // Bowed string harmonic richness (fundamental + soft 2nd & 3rd)
            let p_l = TAU * f * t;
            let p_r = TAU * f * detune * t + 0.4;
            let bow_l = p_l.sin() + 0.30 * (2.0 * p_l).sin() + 0.12 * (3.0 * p_l).sin();
            let bow_r = p_r.sin() + 0.30 * (2.0 * p_r).sin() + 0.12 * (3.0 * p_r).sin();
            sl += bow_l * w_amp * bar_lfo;
            sr_val += bow_r * w_amp * bar_lfo;
        }

        // Documentary rhythmic pulse (eighth-note muted cello/tom heartbeat with 2ms click-free attack)
        let eighth = beat_s * 0.5;
        let phase_e = t % eighth;
        let step_idx = (t / eighth).floor() as u64;
        let accent = if step_idx % 4 == 0 { 1.0 } else { 0.48 };
        let pulse_env = smoothstep(phase_e / 0.002) * (-phase_e / 0.075).exp() * accent * pulse_amt;
        let pulse_tone = (TAU * (root * 0.99) * phase_e + (1.0 - (-phase_e * 22.0).exp())).sin();
        let pulse = pulse_tone * pulse_env * 0.36;

        // Subtle air/bow texture
        let air = (rng.next_normal() as f64) * 0.008;

        left[i] = ((sl + pulse + air) * master_env) as f32;
        right[i] = ((sr_val + pulse * 0.96 - air) * master_env) as f32;
    }

    // Add deep orchestral drum accents on scene cut timestamps
    for &at in &spec.accent_times_sec {
        if !at.is_finite() || at < 0.0 {
            continue;
        }
        let s0 = (at * sr).round() as usize;
        let hit_len = ((0.55 * sr) as usize).min(samples.saturating_sub(s0));
        let mut ph = 0.0_f64;
        for j in 0..hit_len {
            let tj = (j as f64) / sr;
            let f = 78.0 * (-tj * 9.0).exp() + 34.0;
            ph += TAU * f / sr;
            let v = (ph.sin() * (-tj / 0.18).exp() * 0.42) as f32;
            left[s0 + j] += v;
            right[s0 + j] += v;
        }
    }

    // Smooth lowpass to keep score warm & out of the way of vocal intelligibility
    let mut lp_l = Biquad::lowpass_butterworth(1650.0, sr);
    let mut lp_r = Biquad::lowpass_butterworth(1650.0, sr);
    for i in 0..samples {
        left[i] = lp_l.process(left[i] as f64) as f32;
        right[i] = lp_r.process(right[i] as f64) as f32;
    }

    (left, right)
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

#[inline]
fn soft_limit_sample(x: f32) -> f32 {
    if !x.is_finite() {
        return 0.0;
    }
    const KNEE: f32 = 0.78;
    let ax = x.abs();
    if ax <= KNEE {
        x
    } else {
        let head = PEAK_LIMITER_CEILING - KNEE;
        let excess = (ax - KNEE) / head;
        x.signum() * (KNEE + head * excess.tanh())
    }
}

/// Mix voice, sidechain-ducked stereo music bed, and constant-power panned procedural SFX into
/// a 16-bit stereo WAV file with soft-knee peak limiting (`0.95`), returning loudness/peak stats.
pub fn mix_audio_map(spec: &AudioMapSpec, out_wav: &Path) -> Result<AudioMixStats> {
    mix_audio_map_with_assets(spec, None, out_wav)
}

/// Mix `AudioMapSpec` resolving `asset://` embedded Cowrie WAVs and relative paths via `AssetLibrary`.
pub fn mix_audio_map_with_assets(
    spec: &AudioMapSpec,
    assets: Option<&AssetLibrary>,
    out_wav: &Path,
) -> Result<AudioMixStats> {
    let sr = if spec.sample_rate == 0 {
        DEFAULT_SAMPLE_RATE
    } else {
        spec.sample_rate
    };

    let load_mono = |src: &str| -> Result<(u32, Vec<f32>)> {
        if let Some(lib) = assets {
            let bytes = lib.load_bytes(src)?;
            read_wav_mono_bytes(&bytes, src)
        } else {
            read_wav_mono_f32(Path::new(src))
        }
    };
    let load_stereo = |src: &str| -> Result<(u32, Vec<f32>, Vec<f32>)> {
        if let Some(lib) = assets {
            let bytes = lib.load_bytes(src)?;
            read_wav_stereo_bytes(&bytes, src)
        } else {
            read_wav_stereo_f32(Path::new(src))
        }
    };

    let voice_loaded = match &spec.voice_wav {
        Some(p) => {
            let (src_sr, mono) = load_mono(p)
                .with_context(|| format!("Failed loading voice WAV `{p}`"))?;
            Some(resample_linear(&mono, src_sr, sr))
        }
        None => None,
    };

    let bed_loaded = match &spec.bed_wav {
        Some(p) => {
            let (src_sr, l, r) = load_stereo(p)
                .with_context(|| format!("Failed loading bed WAV `{p}`"))?;
            Some((
                resample_linear(&l, src_sr, sr),
                resample_linear(&r, src_sr, sr),
            ))
        }
        None => None,
    };

    let mut loaded_voice_tracks: Vec<(usize, f32, f32, Vec<f32>)> =
        Vec::with_capacity(spec.voice_tracks.len());
    for vt in &spec.voice_tracks {
        if !vt.start_sec.is_finite() || vt.start_sec < 0.0 || vt.start_sec > 86_400.0 {
            bail!("Invalid voice_track start_sec {}", vt.start_sec);
        }
        let (src_sr, mono) = load_mono(&vt.wav)
            .with_context(|| format!("Failed loading voice track `{}`", vt.wav))?;
        let mut resampled = resample_linear(&mono, src_sr, sr);
        apply_voice_profile(&mut resampled, vt.profile, sr as f64);
        let fin = (vt.fade_in_sec.max(0.0) * (sr as f64)).round() as usize;
        let fout = (vt.fade_out_sec.max(0.0) * (sr as f64)).round() as usize;
        let vlen = resampled.len();
        for k in 0..vlen {
            let mut env = 1.0_f32;
            if fin > 0 && k < fin {
                env *= vt.fade_curve.eval_in((k as f32) / (fin as f32));
            }
            if fout > 0 && vlen.saturating_sub(k) < fout {
                let t_out = 1.0 - ((vlen - k) as f32) / (fout as f32);
                env *= vt.fade_curve.eval_out(t_out);
            }
            resampled[k] *= env;
        }
        let start_idx = (vt.start_sec * (sr as f64)).round() as usize;
        loaded_voice_tracks.push((start_idx, vt.gain, vt.pan, resampled));
    }

    let mut loaded_music_stems: Vec<(&MusicStemSpec, Vec<f32>, Vec<f32>)> =
        Vec::with_capacity(spec.music_stems.len());
    for ms in &spec.music_stems {
        if !ms.start_sec.is_finite() || ms.start_sec < 0.0 || ms.start_sec > 86_400.0 {
            bail!("Invalid music_stem start_sec {}", ms.start_sec);
        }
        let (src_sr, l, r) = load_stereo(&ms.wav)
            .with_context(|| format!("Failed loading music stem `{}`", ms.wav))?;
        loaded_music_stems.push((ms, resample_linear(&l, src_sr, sr), resample_linear(&r, src_sr, sr)));
    }

    let n = if spec.duration_sec.is_finite() && spec.duration_sec > 0.0 {
        if spec.duration_sec > 86_400.0 {
            bail!("Audio duration_sec {} exceeds 24h safety bound", spec.duration_sec);
        }
        ((spec.duration_sec * (sr as f64)).round() as usize).max(1)
    } else if !spec.duration_sec.is_finite() {
        bail!("Audio duration_sec must be finite");
    } else {
        let mut inferred = 0usize;
        if let Some(v) = &voice_loaded {
            inferred = inferred.max(v.len());
        }
        for (start_idx, _, _, buf) in &loaded_voice_tracks {
            inferred = inferred.max(start_idx.saturating_add(buf.len()));
        }
        if let Some((bl, _)) = &bed_loaded {
            inferred = inferred.max(bl.len());
        }
        for (ms, bl, _) in &loaded_music_stems {
            let s0 = (ms.start_sec * (sr as f64)).round() as usize;
            let len = ms
                .duration_sec
                .filter(|d| d.is_finite() && *d >= 0.0 && *d <= 86_400.0)
                .map(|d| (d * (sr as f64)).round() as usize)
                .unwrap_or(bl.len());
            inferred = inferred.max(s0.saturating_add(len));
        }
        for ev in &spec.sfx {
            if ev.time_sec.is_finite() && ev.time_sec >= 0.0 && ev.time_sec <= 86_400.0 {
                let end_s = (ev.time_sec + sfx_duration_sec(&ev.kind)).max(0.0);
                inferred = inferred.max((end_s * (sr as f64)).ceil() as usize);
            }
        }
        inferred
    };

    if n == 0 {
        bail!(
            "Audio mix duration resolved to 0 samples; set `duration_sec > 0`, `voice_wav`, `voice_tracks`, `bed_wav`, `music_stems`, `procedural_score`, or `sfx`"
        );
    }

    // Build stereo voice bus + mono sidechain detector across legacy `voice_wav` + `voice_tracks`.
    let mut voice_l = vec![0.0_f32; n];
    let mut voice_r = vec![0.0_f32; n];
    let mut voice_detector = vec![0.0_f32; n];
    let has_any_voice = voice_loaded.is_some() || !loaded_voice_tracks.is_empty();

    if let Some(v) = voice_loaded {
        let fitted = fit_to_len(v, n);
        for i in 0..n {
            voice_l[i] += fitted[i];
            voice_r[i] += fitted[i];
            voice_detector[i] += fitted[i];
        }
    }

    for (start_idx, gain, pan, buf) in loaded_voice_tracks {
        if start_idx >= n {
            continue;
        }
        let g = if gain.is_finite() { gain } else { 1.0 };
        let p = if pan.is_finite() { pan.clamp(-1.0, 1.0) } else { 0.0 };
        let ang = ((p + 1.0) as f64) * (PI * 0.25);
        // Scale so center pan (0.0) keeps unity mono gain matching legacy voice_wav behavior
        let gl = (g as f64 * ang.cos() * std::f64::consts::SQRT_2) as f32;
        let gr = (g as f64 * ang.sin() * std::f64::consts::SQRT_2) as f32;
        let count = buf.len().min(n - start_idx);
        for k in 0..count {
            let s = buf[k];
            voice_l[start_idx + k] += s * gl;
            voice_r[start_idx + k] += s * gr;
            voice_detector[start_idx + k] += s * g;
        }
    }

    let (bed_l, bed_r) = match bed_loaded {
        Some((l, r)) => (fit_to_len(l, n), fit_to_len(r, n)),
        None => (vec![0.0_f32; n], vec![0.0_f32; n]),
    };

    let has_music = (spec.bed_wav.is_some() && spec.bed_gain.abs() > 1e-6)
        || !loaded_music_stems.is_empty()
        || spec.procedural_score.is_some();

    let duck = if has_music && has_any_voice {
        compute_sidechain_duck_envelope(&voice_detector, sr, spec.duck_floor, spec.duck_strength)
    } else {
        vec![1.0_f32; n]
    };

    // Accumulate weighted music stems + optional procedural documentary score onto stereo score bus
    let mut score_l = vec![0.0_f32; n];
    let mut score_r = vec![0.0_f32; n];
    for (ms, sl, sr_buf) in &loaded_music_stems {
        if sl.is_empty() {
            continue;
        }
        let s0 = (ms.start_sec.max(0.0) * (sr as f64)).round() as usize;
        if s0 >= n {
            continue;
        }
        let target_len = ms
            .duration_sec
            .map(|d| (d.max(0.0) * (sr as f64)).round() as usize)
            .unwrap_or_else(|| if ms.loop_stem { n - s0 } else { sl.len() })
            .min(n - s0);
        let fin = (ms.fade_in_sec.max(0.0) * (sr as f64)).round() as usize;
        let fout = (ms.fade_out_sec.max(0.0) * (sr as f64)).round() as usize;
        let dw = ms.duck_weight.clamp(0.0, 1.0);
        for k in 0..target_len {
            let src_i = if ms.loop_stem {
                k % sl.len()
            } else if k < sl.len() {
                k
            } else {
                break;
            };
            let mut env = 1.0_f32;
            if fin > 0 && k < fin {
                env *= ms.fade_curve.eval_in((k as f32) / (fin as f32));
            }
            if fout > 0 && target_len.saturating_sub(k) < fout {
                let t_out = 1.0 - ((target_len - k) as f32) / (fout as f32);
                env *= ms.fade_curve.eval_out(t_out);
            }
            let d = 1.0 - (1.0 - duck[s0 + k]) * dw;
            score_l[s0 + k] += sl[src_i] * ms.gain * env * d;
            score_r[s0 + k] += sr_buf[src_i] * ms.gain * env * d;
        }
    }

    if let Some(ps) = &spec.procedural_score {
        let (pl, pr) = synthesize_procedural_score(ps, sr, n);
        let dw = ps.duck_weight.clamp(0.0, 1.0);
        for i in 0..n {
            let d = 1.0 - (1.0 - duck[i]) * dw;
            score_l[i] += pl[i] * ps.gain * d;
            score_r[i] += pr[i] * ps.gain * d;
        }
    }

    // Synthesize and constant-power pan all procedural & modal Foley SFX events.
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

        // Support dynamic stereo pan trajectory for WhipWhoosh!
        if let SfxKind::WhipWhoosh {
            pan_start,
            pan_end,
            ..
        } = ev.kind
            && (pan_start - pan_end).abs() > 1e-3
        {
            let ps = pan_start.clamp(-1.0, 1.0) as f64;
            let pe = pan_end.clamp(-1.0, 1.0) as f64;
            let total = sig.len().max(1) as f64;
            for k in 0..count {
                let u = ((src_start + k) as f64) / total;
                let pan = (ps + (pe - ps) * u).clamp(-1.0, 1.0);
                let ang = (pan + 1.0) * (PI * 0.25);
                let s = sig[src_start + k];
                sfx_l[dst_start + k] += s * (gain as f64 * ang.cos()) as f32;
                sfx_r[dst_start + k] += s * (gain as f64 * ang.sin()) as f32;
            }
        } else {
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
    }

    if spec.reverb_mix > 1e-4 {
        apply_stereo_room_reverb(&mut sfx_l, &mut sfx_r, sr, spec.reverb_mix);
    }

    // Apply timed Cinema Audio Transition DSP cues (SVF Filter Sweeps, Tape Stops, Reverse-Reverb Pre-Swells)
    let mut bed_l = bed_l;
    let mut bed_r = bed_r;
    for tr in &spec.audio_transitions {
        if !tr.cut_time_sec.is_finite() || tr.cut_time_sec < 0.0 {
            continue;
        }
        if tr.spec.filter_sweep != FilterSweepKind::None {
            apply_svf_filter_sweep(
                &mut score_l,
                &mut score_r,
                sr,
                tr.cut_time_sec,
                tr.spec.filter_sweep,
                tr.spec.sweep_dur_sec,
                tr.spec.sweep_resonance,
            );
            apply_svf_filter_sweep(
                &mut bed_l,
                &mut bed_r,
                sr,
                tr.cut_time_sec,
                tr.spec.filter_sweep,
                tr.spec.sweep_dur_sec,
                tr.spec.sweep_resonance,
            );
        }
        if tr.spec.tape_stop {
            apply_tape_stop_window(
                &mut score_l,
                &mut score_r,
                sr,
                tr.cut_time_sec,
                tr.spec.tape_stop_dur_sec,
            );
            apply_tape_stop_window(
                &mut bed_l,
                &mut bed_r,
                sr,
                tr.cut_time_sec,
                tr.spec.tape_stop_dur_sec,
            );
        }
        if tr.spec.reverse_reverb {
            add_reverse_reverb_swell(
                &mut sfx_l,
                &mut sfx_r,
                sr,
                tr.cut_time_sec,
                tr.spec.reverse_reverb_dur_sec,
                tr.spec.reverse_reverb_gain,
            );
        }
    }

    // Sum buses with per-sample soft-knee limiting so brief Foley spikes never crush narration loudness.
    let mut mix_l = vec![0.0_f32; n];
    let mut mix_r = vec![0.0_f32; n];
    let mut peak = 0.0_f32;

    for i in 0..n {
        let vl = voice_l[i] * spec.voice_gain;
        let vr = voice_r[i] * spec.voice_gain;
        let d = duck[i];
        let l = soft_limit_sample(vl + bed_l[i] * spec.bed_gain * d + score_l[i] + sfx_l[i] * spec.sfx_gain);
        let r = soft_limit_sample(vr + bed_r[i] * spec.bed_gain * d + score_r[i] + sfx_r[i] * spec.sfx_gain);
        mix_l[i] = l;
        mix_r[i] = r;
        peak = peak.max(l.abs()).max(r.abs());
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

/// Apply a 2-pole Chamberlin State Variable Filter sweep across `[cut_sec - dur/2, cut_sec + dur/2]`.
fn apply_svf_filter_sweep(
    buf_l: &mut [f32],
    buf_r: &mut [f32],
    sr: u32,
    cut_sec: f64,
    kind: FilterSweepKind,
    dur_sec: f64,
    resonance: f32,
) {
    let n = buf_l.len().min(buf_r.len());
    if n == 0 || dur_sec <= 0.01 {
        return;
    }
    let dur = dur_sec.clamp(0.05, 8.0);
    let half = dur * 0.5;
    let s0 = ((cut_sec - half).max(0.0) * sr as f64).round() as usize;
    let s1 = (((cut_sec + half) * sr as f64).round() as usize).min(n);
    if s1 <= s0 + 4 {
        return;
    }

    let q_damp = (1.4 - resonance.clamp(0.0, 0.85) * 1.1).max(0.25);
    let (mut lp_l, mut bp_l) = (0.0_f64, 0.0_f64);
    let (mut lp_r, mut bp_r) = (0.0_f64, 0.0_f64);
    let len = (s1 - s0) as f64;
    let sr_f = sr as f64;

    for i in s0..s1 {
        let u = ((i - s0) as f64) / len;
        // Exponential frequency sweep for musical perception
        let (fc, is_hp) = match kind {
            FilterSweepKind::LowPassOpen => (420.0 * (16_000.0_f64 / 420.0).powf(u), false),
            FilterSweepKind::LowPassClose => (16_000.0 * (420.0_f64 / 16_000.0).powf(u), false),
            FilterSweepKind::HighPassOpen => (2_400.0 * (35.0_f64 / 2_400.0).powf(u), true),
            FilterSweepKind::HighPassClose => (35.0 * (2_400.0_f64 / 35.0).powf(u), true),
            FilterSweepKind::None => return,
        };
        let f_coeff = (2.0 * (PI * fc.min(sr_f * 0.38) / sr_f).sin()).min(0.85);
        // Smooth edge blend (first/last 12%) so entering/leaving the sweep window never clicks
        let edge = ((u / 0.12).min(1.0)).min(((1.0 - u) / 0.12).min(1.0)) as f32;

        let xl = buf_l[i] as f64;
        let hp_l = xl - lp_l - (q_damp as f64) * bp_l;
        bp_l += f_coeff * hp_l;
        lp_l += f_coeff * bp_l;
        let out_l = if is_hp { hp_l } else { lp_l } as f32;
        buf_l[i] = buf_l[i] * (1.0 - edge) + out_l * edge;

        let xr = buf_r[i] as f64;
        let hp_r = xr - lp_r - (q_damp as f64) * bp_r;
        bp_r += f_coeff * hp_r;
        lp_r += f_coeff * bp_r;
        let out_r = if is_hp { hp_r } else { lp_r } as f32;
        buf_r[i] = buf_r[i] * (1.0 - edge) + out_r * edge;
    }
}

/// Apply an analog tape / vinyl spin-down (`1.0x -> 0.06x` playback rate) ending at `cut_sec`.
fn apply_tape_stop_window(buf_l: &mut [f32], buf_r: &mut [f32], sr: u32, cut_sec: f64, dur_sec: f64) {
    let n = buf_l.len().min(buf_r.len());
    if n == 0 || dur_sec <= 0.02 {
        return;
    }
    let dur = dur_sec.clamp(0.08, 3.0);
    let s1 = ((cut_sec * sr as f64).round() as usize).min(n);
    let len = (dur * sr as f64).round() as usize;
    let s0 = s1.saturating_sub(len);
    if s1 <= s0 + 8 {
        return;
    }
    let orig_l = buf_l[s0..s1].to_vec();
    let orig_r = buf_r[s0..s1].to_vec();
    let m = orig_l.len();
    let mut pos = 0.0_f64;
    for k in 0..m {
        let u = (k as f64) / (m as f64);
        // Decelerating speed curve: 1.0 -> 0.06
        let rate = 1.0 - 0.94 * u * u;
        let idx = (pos.floor() as usize).min(m - 1);
        let next = (idx + 1).min(m - 1);
        let frac = (pos - idx as f64) as f32;
        // Fade to zero over last 15% to prevent a DC click at the cut
        let tail_env = if u > 0.85 {
            ((1.0 - u) / 0.15) as f32
        } else {
            1.0
        };
        buf_l[s0 + k] = (orig_l[idx] * (1.0 - frac) + orig_l[next] * frac) * tail_env;
        buf_r[s0 + k] = (orig_r[idx] * (1.0 - frac) + orig_r[next] * frac) * tail_env;
        pos += rate;
    }
}

/// Synthesize a time-reversed Schroeder stereo reverb crescendo peaking at `cut_sec`.
fn add_reverse_reverb_swell(
    sfx_l: &mut [f32],
    sfx_r: &mut [f32],
    sr: u32,
    cut_sec: f64,
    dur_sec: f64,
    gain: f32,
) {
    let n = sfx_l.len().min(sfx_r.len());
    if n == 0 || dur_sec <= 0.05 || gain <= 1e-4 {
        return;
    }
    let dur = dur_sec.clamp(0.15, 2.5);
    let len = (dur * sr as f64).round() as usize;
    let end_idx = ((cut_sec * sr as f64).round() as usize).min(n);
    if end_idx < 8 || len < 8 {
        return;
    }

    // Excite Schroeder reverb with a rich warm transient chord + filtered air burst
    let mut wet_l = vec![0.0_f32; len];
    let mut wet_r = vec![0.0_f32; len];
    let mut rng = XorShift64::new(0x5245_5652 ^ (end_idx as u64));
    let burst_len = ((0.065 * sr as f64) as usize).min(len);
    for k in 0..burst_len {
        let t = (k as f64) / (sr as f64);
        let env = (-(t * 48.0)).exp() as f32;
        let chord = ((TAU * 220.0 * t).sin() * 0.45
            + (TAU * 329.63 * t).sin() * 0.30
            + (TAU * 440.0 * t).sin() * 0.25) as f32;
        let air = rng.next_normal() * 0.28;
        wet_l[k] = (chord + air) * env;
        wet_r[k] = (chord + rng.next_normal() * 0.28) * env;
    }
    apply_stereo_room_reverb(&mut wet_l, &mut wet_r, sr, 0.92);

    // Time-reverse & shape into an exponential suction crescendo landing right on `cut_sec`
    let start_idx = end_idx.saturating_sub(len);
    let copy_len = end_idx - start_idx;
    let src_offset = len - copy_len;
    for k in 0..copy_len {
        let rev_i = len - 1 - (src_offset + k);
        let u = (k as f32) / (copy_len as f32);
        let crescendo = u * u * (1.0 - smoothstep_f32(0.96, 1.0, u) * 0.35);
        sfx_l[start_idx + k] += wet_l[rev_i] * gain * crescendo;
        sfx_r[start_idx + k] += wet_r[rev_i] * gain * crescendo;
    }
}

#[inline]
fn smoothstep_f32(edge0: f32, edge1: f32, x: f32) -> f32 {
    let t = ((x - edge0) / (edge1 - edge0).max(1e-6)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Automatically generate coupled stereo-panned Foley SFX + optional DSP cues for a video transition boundary.
pub fn coupled_transition_audio(
    kind: crate::timeline::TransitionKind,
    cut_sec: f64,
    overlap_sec: f64,
    audio_tr: Option<&AudioTransitionSpec>,
    global_auto_sfx: bool,
) -> (Vec<SfxEvent>, Option<AudioTransitionEvent>) {
    use crate::timeline::TransitionKind;

    let mut sfx_out = Vec::new();
    let mut cue_spec = audio_tr.cloned().unwrap_or_default();
    let want_sfx = audio_tr
        .and_then(|a| a.auto_sfx)
        .unwrap_or(global_auto_sfx);

    let dur = overlap_sec.clamp(0.18, 1.2) as f32;
    if want_sfx {
        match kind {
            TransitionKind::WhipPanLeft => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - (dur as f64) * 0.5).max(0.0),
                kind: SfxKind::WhipWhoosh {
                    dur_s: dur.max(0.28),
                    pan_start: 0.75,
                    pan_end: -0.75,
                    pitch_hz: 740.0,
                },
                pan: 0.0,
                gain: 0.72,
            }),
            TransitionKind::WhipPanRight => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - (dur as f64) * 0.5).max(0.0),
                kind: SfxKind::WhipWhoosh {
                    dur_s: dur.max(0.28),
                    pan_start: -0.75,
                    pan_end: 0.75,
                    pitch_hz: 740.0,
                },
                pan: 0.0,
                gain: 0.72,
            }),
            TransitionKind::WhipPanUp | TransitionKind::WhipPanDown => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - (dur as f64) * 0.5).max(0.0),
                kind: SfxKind::WhipWhoosh {
                    dur_s: dur.max(0.28),
                    pan_start: 0.0,
                    pan_end: 0.0,
                    pitch_hz: 620.0,
                },
                pan: 0.0,
                gain: 0.68,
            }),
            TransitionKind::OpticalCrossZoom => {
                sfx_out.push(SfxEvent {
                    time_sec: (cut_sec - 0.55).max(0.0),
                    kind: SfxKind::TensionRiser {
                        dur_s: 0.60,
                        start_hz: 110.0,
                        end_hz: 820.0,
                    },
                    pan: 0.0,
                    gain: 0.42,
                });
                sfx_out.push(SfxEvent {
                    time_sec: cut_sec,
                    kind: SfxKind::SubDrop {
                        start_hz: 84.0,
                        end_hz: 28.0,
                        dur_s: 0.48,
                    },
                    pan: 0.0,
                    gain: 0.65,
                });
            }
            TransitionKind::FilmBurn | TransitionKind::FilmSpliceJump => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - (dur as f64) * 0.45).max(0.0),
                kind: SfxKind::SparkCrackle {
                    dur_s: dur.max(0.32),
                    density: 0.75,
                },
                pan: 0.0,
                gain: 0.48,
            }),
            TransitionKind::DipToWhite => {
                if !cue_spec.reverse_reverb {
                    cue_spec.reverse_reverb = true;
                    cue_spec.reverse_reverb_dur_sec = 0.55;
                    cue_spec.reverse_reverb_gain = 0.52;
                }
                sfx_out.push(SfxEvent {
                    time_sec: cut_sec,
                    kind: SfxKind::MetallicImpact {
                        material: MetalMaterial::Brass,
                        size: 0.85,
                        hardness: 0.55,
                        decay_s: 0.45,
                    },
                    pan: 0.0,
                    gain: 0.35,
                });
            }
            TransitionKind::AnamorphicStreakWipe => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - (dur as f64) * 0.45).max(0.0),
                kind: SfxKind::WhipWhoosh {
                    dur_s: dur.max(0.35),
                    pan_start: -0.6,
                    pan_end: 0.6,
                    pitch_hz: 960.0,
                },
                pan: 0.0,
                gain: 0.52,
            }),
            TransitionKind::TapeDrop => {
                if !cue_spec.tape_stop {
                    cue_spec.tape_stop = true;
                    cue_spec.tape_stop_dur_sec = (dur as f64).clamp(0.22, 0.55);
                }
                sfx_out.push(SfxEvent {
                    time_sec: (cut_sec - 0.12).max(0.0),
                    kind: SfxKind::SparkCrackle {
                        dur_s: 0.25,
                        density: 0.55,
                    },
                    pan: 0.0,
                    gain: 0.35,
                });
            }
            TransitionKind::GlitchSplit => {
                sfx_out.push(SfxEvent {
                    time_sec: (cut_sec - 0.06).max(0.0),
                    kind: SfxKind::LaserSlice,
                    pan: 0.0,
                    gain: 0.48,
                });
                sfx_out.push(SfxEvent {
                    time_sec: cut_sec,
                    kind: SfxKind::BitCascade { pitch_mul: 1.35 },
                    pan: 0.25,
                    gain: 0.55,
                });
            }
            TransitionKind::SlidePushLeft | TransitionKind::SlidePushRight => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - (dur as f64) * 0.4).max(0.0),
                kind: SfxKind::PaperSwish,
                pan: if matches!(kind, TransitionKind::SlidePushLeft) {
                    -0.35
                } else {
                    0.35
                },
                gain: 0.45,
            }),
            TransitionKind::ApertureIris => sfx_out.push(SfxEvent {
                time_sec: (cut_sec - 0.12).max(0.0),
                kind: SfxKind::MechanicalRatchet {
                    clicks: 4,
                    rate_hz: 24.0,
                    pitch_hz: 1850.0,
                },
                pan: 0.0,
                gain: 0.38,
            }),
            TransitionKind::Cut
            | TransitionKind::Crossfade
            | TransitionKind::FadeToBlack
            | TransitionKind::WipeLeft
            | TransitionKind::LumaFade
            | TransitionKind::LumaFadeBright
            | TransitionKind::DirectionalWarp => {}
        }
    }

    let has_dsp = cue_spec.filter_sweep != FilterSweepKind::None
        || cue_spec.reverse_reverb
        || cue_spec.tape_stop;
    let cue = if has_dsp {
        Some(AudioTransitionEvent {
            cut_time_sec: cut_sec,
            spec: cue_spec,
        })
    } else {
        None
    };
    (sfx_out, cue)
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
            voice_tracks: Vec::new(),
            music_stems: Vec::new(),
            procedural_score: None,
            reverb_mix: 0.0,
            auto_transition_sfx: false,
            audio_transitions: Vec::new(),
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
            voice_tracks: Vec::new(),
            music_stems: Vec::new(),
            procedural_score: None,
            reverb_mix: 0.0,
            auto_transition_sfx: false,
            audio_transitions: Vec::new(),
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

    #[test]
    fn physical_modal_foley_and_multistem_score_verify() {
        let out_path = test_temp_path("modal_foley_score");
        let v1_path = test_temp_path("voice_narrator");
        let v2_path = test_temp_path("voice_enzo");

        let sr = DEFAULT_SAMPLE_RATE;
        let clip_n = (sr as usize) / 2;
        let tone1: Vec<f32> = (0..clip_n)
            .map(|i| (0.4 * (TAU * 220.0 * (i as f64) / (sr as f64)).sin()) as f32)
            .collect();
        let tone2: Vec<f32> = (0..clip_n)
            .map(|i| (0.4 * (TAU * 310.0 * (i as f64) / (sr as f64)).sin()) as f32)
            .collect();
        write_wav_stereo_16(&v1_path, sr, &tone1, &tone1).unwrap();
        write_wav_stereo_16(&v2_path, sr, &tone2, &tone2).unwrap();

        let kinds = [
            SfxKind::MetallicImpact {
                material: MetalMaterial::Steel,
                size: 1.0,
                hardness: 0.85,
                decay_s: 0.5,
            },
            SfxKind::CoinDrop {
                bounces: 4,
                base_freq_hz: 2600.0,
            },
            SfxKind::DoorSlam { weight: 1.2 },
            SfxKind::MechanicalRatchet {
                clicks: 6,
                rate_hz: 14.0,
                pitch_hz: 1500.0,
            },
            SfxKind::WhipWhoosh {
                dur_s: 0.35,
                pan_start: -0.9,
                pan_end: 0.9,
                pitch_hz: 720.0,
            },
            SfxKind::EngineRev {
                dur_s: 1.0,
                start_rpm: 1400.0,
                peak_rpm: 7200.0,
                end_rpm: 2400.0,
                cylinders: 12,
            },
            SfxKind::TensionRiser {
                dur_s: 0.9,
                start_hz: 90.0,
                end_hz: 900.0,
            },
            SfxKind::SubDrop {
                start_hz: 84.0,
                end_hz: 28.0,
                dur_s: 0.65,
            },
            SfxKind::PaperSnap { stiffness: 0.8 },
            SfxKind::SparkCrackle {
                dur_s: 0.45,
                density: 42.0,
            },
        ];

        let mut events = Vec::new();
        for (i, k) in kinds.iter().enumerate() {
            let mut r1 = XorShift64::new(500 + i as u64);
            let mut r2 = XorShift64::new(500 + i as u64);
            let a = synthesize_sfx(k, sr, &mut r1);
            let b = synthesize_sfx(k, sr, &mut r2);
            assert_eq!(a, b, "modal SFX {k:?} not deterministic");
            assert!(a.iter().all(|s| s.is_finite()), "non-finite in {k:?}");
            let peak = a.iter().fold(0.0_f32, |m, &s| m.max(s.abs()));
            assert!(peak > 0.01, "silent modal SFX {k:?}");
            events.push(SfxEvent {
                time_sec: (i as f64) * 0.25,
                kind: k.clone(),
                pan: 0.0,
                gain: 0.75,
            });
        }

        let spec = AudioMapSpec {
            duration_sec: 3.5,
            reverb_mix: 0.16,
            voice_tracks: vec![
                VoiceTrackSpec {
                    wav: v1_path.to_string_lossy().into_owned(),
                    start_sec: 0.2,
                    gain: 0.95,
                    pan: 0.0,
                    speaker: Some("Narrator".to_string()),
                    profile: VoiceProfile::NarratorWarm,
                    fade_in_sec: 0.02,
                    fade_out_sec: 0.02,
                    fade_curve: FadeCurve::EqualPower,
                },
                VoiceTrackSpec {
                    wav: v2_path.to_string_lossy().into_owned(),
                    start_sec: 1.5,
                    gain: 0.90,
                    pan: 0.25,
                    speaker: Some("Enzo Ferrari".to_string()),
                    profile: VoiceProfile::RoomDialogue,
                    fade_in_sec: 0.02,
                    fade_out_sec: 0.02,
                    fade_curve: FadeCurve::EqualPower,
                },
            ],
            procedural_score: Some(ProceduralScoreSpec {
                mood: ScoreMood::TenseDocumentary,
                bpm: 112.0,
                root_hz: 73.42,
                gain: 0.24,
                duck_weight: 0.85,
                accent_times_sec: vec![0.0, 1.5, 2.8],
            }),
            sfx: events,
            ..AudioMapSpec::default()
        };

        let stats = mix_audio_map(&spec, &out_path).expect("mix multi-stem modal audio");
        assert!(stats.mean_db > -45.0 && stats.mean_db < -1.0, "bad mean_db {}", stats.mean_db);
        assert!(stats.peak_db <= 0.0, "clipping peak_db {}", stats.peak_db);

        let _ = std::fs::remove_file(&v1_path);
        let _ = std::fs::remove_file(&v2_path);
        let _ = std::fs::remove_file(&out_path);
    }

    #[test]
    fn cinema_audio_transitions_equal_power_svf_reverse_reverb_and_tape_stop() {
        // Equal power midpoint check: sin^2(pi/4) + cos^2(pi/4) == 1.0
        let f_in = FadeCurve::EqualPower.eval_in(0.5);
        let f_out = FadeCurve::EqualPower.eval_out(0.5);
        assert!((f_in * f_in + f_out * f_out - 1.0).abs() < 1e-5);

        let out_path = test_temp_path("cinema_audio_transitions");
        let (auto_sfx, cue) = coupled_transition_audio(
            crate::timeline::TransitionKind::WhipPanLeft,
            1.2,
            0.4,
            Some(&AudioTransitionSpec {
                filter_sweep: FilterSweepKind::LowPassOpen,
                sweep_dur_sec: 0.6,
                reverse_reverb: true,
                reverse_reverb_dur_sec: 0.5,
                tape_stop: true,
                tape_stop_dur_sec: 0.35,
                ..AudioTransitionSpec::default()
            }),
            true,
        );
        assert_eq!(auto_sfx.len(), 1);
        assert!(cue.is_some());

        let spec = AudioMapSpec {
            duration_sec: 2.5,
            procedural_score: Some(ProceduralScoreSpec {
                mood: ScoreMood::MechanicalDrive,
                bpm: 110.0,
                root_hz: 73.42,
                gain: 0.30,
                duck_weight: 0.8,
                accent_times_sec: vec![0.0, 1.2],
            }),
            audio_transitions: vec![cue.unwrap()],
            sfx: auto_sfx,
            ..AudioMapSpec::default()
        };
        let stats = mix_audio_map(&spec, &out_path).expect("mix cinema transitions");
        assert!(stats.mean_db > -45.0 && stats.peak_db <= 0.0);
        let _ = std::fs::remove_file(&out_path);
    }
}
