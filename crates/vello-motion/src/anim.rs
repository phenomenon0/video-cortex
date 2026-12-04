use crate::ir::{AnimValue, ColorTrack, Easing, SpringConfig};
use vello::peniko::Color;

/// Evaluate an easing function for `t` in `[0.0, 1.0]`.
pub fn apply_easing(easing: Easing, t: f64) -> f64 {
    let t = t.clamp(0.0, 1.0);
    match easing {
        Easing::Linear => t,
        Easing::EaseInQuad => t * t,
        Easing::EaseOutQuad => 1.0 - (1.0 - t) * (1.0 - t),
        Easing::EaseInOutQuad => {
            if t < 0.5 {
                2.0 * t * t
            } else {
                1.0 - (-2.0 * t + 2.0).powi(2) / 2.0
            }
        }
        Easing::EaseInCubic => t * t * t,
        Easing::EaseOutCubic => 1.0 - (1.0 - t).powi(3),
        Easing::EaseInOutCubic => {
            if t < 0.5 {
                4.0 * t * t * t
            } else {
                1.0 - (-2.0 * t + 2.0).powi(3) / 2.0
            }
        }
        Easing::EaseOutExpo => {
            if t >= 1.0 {
                1.0
            } else {
                1.0 - 2.0_f64.powf(-10.0 * t)
            }
        }
        Easing::EaseOutBack => {
            const C1: f64 = 1.70158;
            const C3: f64 = C1 + 1.0;
            1.0 + C3 * (t - 1.0).powi(3) + C1 * (t - 1.0).powi(2)
        }
        Easing::Step => {
            if t >= 1.0 {
                1.0
            } else {
                0.0
            }
        }
    }
}

/// Closed-form analytical damped harmonic oscillator for deterministic spring physics.
pub fn eval_spring(cfg: &SpringConfig, frame: f64, fps: f64) -> f64 {
    if frame <= cfg.start_frame {
        return cfg.from;
    }
    let t = (frame - cfg.start_frame) / fps.max(1.0);
    let m = cfg.mass.max(1e-4);
    let k = cfg.stiffness.max(1e-4);
    let c = cfg.damping.max(0.0);

    let y0 = cfg.from - cfg.to;
    let v0 = cfg.initial_velocity;
    let omega0 = (k / m).sqrt();
    let zeta = c / (2.0 * (k * m).sqrt());

    let y = if zeta < 1.0 - 1e-6 {
        // Underdamped
        let omega_d = omega0 * (1.0 - zeta * zeta).sqrt();
        let a = y0;
        let b = (v0 + zeta * omega0 * y0) / omega_d;
        (-zeta * omega0 * t).exp() * (a * (omega_d * t).cos() + b * (omega_d * t).sin())
    } else if (zeta - 1.0).abs() <= 1e-6 {
        // Critically damped
        (-omega0 * t).exp() * (y0 + (v0 + omega0 * y0) * t)
    } else {
        // Overdamped
        let root = (zeta * zeta - 1.0).sqrt();
        let r1 = -omega0 * (zeta - root);
        let r2 = -omega0 * (zeta + root);
        let c1 = (v0 - r2 * y0) / (r1 - r2);
        let c2 = y0 - c1;
        c1 * (r1 * t).exp() + c2 * (r2 * t).exp()
    };

    cfg.to + y
}

/// Evaluate an `AnimValue` at a given `frame` and `fps`.
pub fn eval_anim(val: &AnimValue, frame: f64, fps: f64) -> f64 {
    match val {
        AnimValue::Constant(v) => *v,
        AnimValue::Spring { spring } => eval_spring(spring, frame, fps),
        AnimValue::Keyframes { keyframes } => {
            if keyframes.is_empty() {
                return 0.0;
            }
            if frame <= keyframes[0].frame {
                return keyframes[0].value;
            }
            for window in keyframes.windows(2) {
                let a = &window[0];
                let b = &window[1];
                if frame <= b.frame {
                    let span = b.frame - a.frame;
                    if span.abs() < 1e-9 {
                        return b.value;
                    }
                    let u = ((frame - a.frame) / span).clamp(0.0, 1.0);
                    let e = apply_easing(a.easing, u);
                    return a.value + (b.value - a.value) * e;
                }
            }
            keyframes.last().map(|k| k.value).unwrap_or(0.0)
        }
        AnimValue::Interpolate(cfg) => {
            let n = cfg.input.len().min(cfg.output.len());
            if n == 0 {
                return 0.0;
            }
            if n == 1 {
                return cfg.output[0];
            }
            if frame <= cfg.input[0] {
                if cfg.clamp {
                    return cfg.output[0];
                }
                let span = (cfg.input[1] - cfg.input[0]).max(1e-9);
                let u = (frame - cfg.input[0]) / span;
                return cfg.output[0] + (cfg.output[1] - cfg.output[0]) * u;
            }
            for i in 0..(n - 1) {
                let x0 = cfg.input[i];
                let x1 = cfg.input[i + 1];
                if frame <= x1 {
                    let span = x1 - x0;
                    if span.abs() < 1e-9 {
                        return cfg.output[i + 1];
                    }
                    let u = ((frame - x0) / span).clamp(0.0, 1.0);
                    let e = apply_easing(cfg.easing, u);
                    return cfg.output[i] + (cfg.output[i + 1] - cfg.output[i]) * e;
                }
            }
            if cfg.clamp {
                cfg.output[n - 1]
            } else {
                let span = (cfg.input[n - 1] - cfg.input[n - 2]).max(1e-9);
                let u = (frame - cfg.input[n - 2]) / span;
                cfg.output[n - 2] + (cfg.output[n - 1] - cfg.output[n - 2]) * u
            }
        }
    }
}

/// RGBA color in `[0.0, 1.0]` sRGB float space.
#[derive(Debug, Clone, Copy)]
pub struct RgbaF32 {
    pub r: f32,
    pub g: f32,
    pub b: f32,
    pub a: f32,
}

impl RgbaF32 {
    pub fn to_peniko(self) -> Color {
        Color::new([
            self.r.clamp(0.0, 1.0),
            self.g.clamp(0.0, 1.0),
            self.b.clamp(0.0, 1.0),
            self.a.clamp(0.0, 1.0),
        ])
    }

    pub fn with_alpha_mul(self, alpha: f32) -> Self {
        Self {
            a: (self.a * alpha).clamp(0.0, 1.0),
            ..self
        }
    }

    pub fn lerp(self, other: Self, t: f32) -> Self {
        Self {
            r: self.r + (other.r - self.r) * t,
            g: self.g + (other.g - self.g) * t,
            b: self.b + (other.b - self.b) * t,
            a: self.a + (other.a - self.a) * t,
        }
    }
}

/// Parse `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, `rgb(...)`, `rgba(...)`, or `@theme.token`.
pub fn parse_color_rgba(input: &str) -> RgbaF32 {
    let s = crate::expr::resolve_color_or_passthrough(input.trim()).trim();
    if let Some(hex) = s.strip_prefix('#') {
        let bytes = hex.as_bytes();
        let hex_nibble = |b: u8| -> u8 {
            match b {
                b'0'..=b'9' => b - b'0',
                b'a'..=b'f' => b - b'a' + 10,
                b'A'..=b'F' => b - b'A' + 10,
                _ => 0,
            }
        };
        let hex_byte = |hi: u8, lo: u8| -> f32 {
            ((hex_nibble(hi) << 4) | hex_nibble(lo)) as f32 / 255.0
        };
        match bytes.len() {
            3 => {
                let r = (hex_nibble(bytes[0]) * 17) as f32 / 255.0;
                let g = (hex_nibble(bytes[1]) * 17) as f32 / 255.0;
                let b = (hex_nibble(bytes[2]) * 17) as f32 / 255.0;
                return RgbaF32 { r, g, b, a: 1.0 };
            }
            4 => {
                let r = (hex_nibble(bytes[0]) * 17) as f32 / 255.0;
                let g = (hex_nibble(bytes[1]) * 17) as f32 / 255.0;
                let b = (hex_nibble(bytes[2]) * 17) as f32 / 255.0;
                let a = (hex_nibble(bytes[3]) * 17) as f32 / 255.0;
                return RgbaF32 { r, g, b, a };
            }
            6 => {
                return RgbaF32 {
                    r: hex_byte(bytes[0], bytes[1]),
                    g: hex_byte(bytes[2], bytes[3]),
                    b: hex_byte(bytes[4], bytes[5]),
                    a: 1.0,
                };
            }
            8 => {
                return RgbaF32 {
                    r: hex_byte(bytes[0], bytes[1]),
                    g: hex_byte(bytes[2], bytes[3]),
                    b: hex_byte(bytes[4], bytes[5]),
                    a: hex_byte(bytes[6], bytes[7]),
                };
            }
            _ => {}
        }
    }

    if let Some(inner) = s
        .strip_prefix("rgba(")
        .or_else(|| s.strip_prefix("rgb("))
        .and_then(|v| v.strip_suffix(')'))
    {
        let parts: Vec<f32> = inner
            .split(',')
            .filter_map(|p| p.trim().parse::<f32>().ok())
            .collect();
        if parts.len() >= 3 {
            return RgbaF32 {
                r: (parts[0] / 255.0).clamp(0.0, 1.0),
                g: (parts[1] / 255.0).clamp(0.0, 1.0),
                b: (parts[2] / 255.0).clamp(0.0, 1.0),
                a: parts.get(3).copied().unwrap_or(1.0).clamp(0.0, 1.0),
            };
        }
    }

    if s.eq_ignore_ascii_case("transparent") {
        return RgbaF32 {
            r: 0.0,
            g: 0.0,
            b: 0.0,
            a: 0.0,
        };
    }

    RgbaF32 {
        r: 1.0,
        g: 1.0,
        b: 1.0,
        a: 1.0,
    }
}

/// Evaluate a `ColorTrack` at a given frame and apply an opacity multiplier.
pub fn eval_color(track: &ColorTrack, frame: f64, alpha_mul: f32) -> Color {
    eval_color_rgba(track, frame)
        .with_alpha_mul(alpha_mul)
        .to_peniko()
}

pub fn eval_color_rgba(track: &ColorTrack, frame: f64) -> RgbaF32 {
    match track {
        ColorTrack::Static(s) => parse_color_rgba(s),
        ColorTrack::Keyframes { keyframes } => {
            if keyframes.is_empty() {
                return RgbaF32 {
                    r: 1.0,
                    g: 1.0,
                    b: 1.0,
                    a: 1.0,
                };
            }
            if frame <= keyframes[0].frame {
                return parse_color_rgba(&keyframes[0].color);
            }
            for window in keyframes.windows(2) {
                let a = &window[0];
                let b = &window[1];
                if frame <= b.frame {
                    let span = b.frame - a.frame;
                    if span.abs() < 1e-9 {
                        return parse_color_rgba(&b.color);
                    }
                    let u = ((frame - a.frame) / span).clamp(0.0, 1.0);
                    let e = apply_easing(a.easing, u) as f32;
                    return parse_color_rgba(&a.color).lerp(parse_color_rgba(&b.color), e);
                }
            }
            parse_color_rgba(&keyframes.last().unwrap().color)
        }
    }
}
