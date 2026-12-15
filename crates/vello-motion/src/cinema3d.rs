//! Pure-Rust 3D cinema math, PBR procedural mechanical & documentary mesh generators
//! (Plane3D, Box3D, Cylinder3D, slotted Clutch Disc3D, Gear3D, sliding steel DoorPair3D,
//! SparkEmitter3D), and a zero-extra-dependency binary glTF 2.0 (`.glb`) loader.

use crate::anim::{eval_anim, eval_color_rgba};
use crate::ir::{AnimValue, ColorTrack};
use anyhow::{Context, Result, bail};
use bytemuck::{Pod, Zeroable};
use serde::{Deserialize, Serialize};
use std::f32::consts::TAU;

fn default_one() -> AnimValue {
    AnimValue::Constant(1.0)
}

fn default_zero() -> AnimValue {
    AnimValue::Constant(0.0)
}

fn default_fov() -> AnimValue {
    AnimValue::Constant(42.0)
}

fn default_focus_dist() -> AnimValue {
    AnimValue::Constant(5.0)
}

fn default_cam_pos() -> [AnimValue; 3] {
    [
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
        AnimValue::Constant(5.0),
    ]
}

fn default_cam_target() -> [AnimValue; 3] {
    [
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
    ]
}

fn default_scale3() -> [AnimValue; 3] {
    [
        AnimValue::Constant(1.0),
        AnimValue::Constant(1.0),
        AnimValue::Constant(1.0),
    ]
}

fn default_zero3() -> [AnimValue; 3] {
    [
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
    ]
}

fn default_roughness() -> f32 {
    0.45
}

fn default_metallic() -> f32 {
    0.15
}

fn default_ambient_strength() -> f64 {
    0.22
}

fn default_ambient_color() -> ColorTrack {
    ColorTrack::Static("#FFE8D0".to_string())
}

fn default_white_color() -> ColorTrack {
    ColorTrack::Static("#FFFFFF".to_string())
}

fn default_dof_max_blur() -> f64 {
    14.0
}

fn default_bloom_threshold() -> f64 {
    0.92
}

fn default_contrast() -> AnimValue {
    AnimValue::Constant(1.04)
}

fn default_true() -> bool {
    true
}

fn default_segments() -> u32 {
    48
}

fn default_teeth() -> u32 {
    16
}

fn default_slots() -> u32 {
    6
}

fn default_spark_count() -> u32 {
    36
}

// ---------------------------------------------------------------------------
// Declarative 2.5D / 3D Cinema & Optical Post-FX Schema
// ---------------------------------------------------------------------------

/// Perspective 3D camera with animated position, target, roll, FOV, rack-focus DoF, and micro-shake.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Camera3D {
    #[serde(default = "default_cam_pos")]
    pub position: [AnimValue; 3],
    #[serde(default = "default_cam_target")]
    pub target: [AnimValue; 3],
    #[serde(default = "default_zero")]
    pub roll_deg: AnimValue,
    #[serde(default = "default_fov")]
    pub fov_deg: AnimValue,
    /// Focal plane distance from camera (world units) for depth-of-field rack focus.
    #[serde(default = "default_focus_dist")]
    pub focus_distance: AnimValue,
    /// Aperture / DoF bokeh strength in `[0.0, 1.0]` (`0.0` = sharp infinite depth).
    #[serde(default = "default_zero")]
    pub aperture: AnimValue,
    /// Subtle handheld documentary shake amplitude (world units).
    #[serde(default = "default_zero")]
    pub shake_amp: AnimValue,
    #[serde(default = "default_shake_freq")]
    pub shake_freq: f64,
}

fn default_shake_freq() -> f64 {
    2.4
}

impl Default for Camera3D {
    fn default() -> Self {
        Self {
            position: default_cam_pos(),
            target: default_cam_target(),
            roll_deg: default_zero(),
            fov_deg: default_fov(),
            focus_distance: default_focus_dist(),
            aperture: default_zero(),
            shake_amp: default_zero(),
            shake_freq: default_shake_freq(),
        }
    }
}

/// 3D point or directional light source (key, rim, neon bounce, tungsten fill).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Light3D {
    #[serde(default = "default_cam_pos")]
    pub position: [AnimValue; 3],
    #[serde(default = "default_white_color")]
    pub color: ColorTrack,
    #[serde(default = "default_one")]
    pub intensity: AnimValue,
    /// When true, `position` is treated as a directional vector from origin toward light.
    #[serde(default)]
    pub directional: bool,
}

/// Optical post-processing pipeline applied on the GPU after 3D PBR + 2D Vello compositing.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PostFxConfig {
    #[serde(default = "default_true")]
    pub dof_enabled: bool,
    #[serde(default = "default_dof_max_blur")]
    pub dof_max_blur: f64,
    /// Cinema shutter motion blur weight (`0.0` = off, `0.5` = 180-deg shutter).
    #[serde(default = "default_zero")]
    pub motion_blur_shutter: AnimValue,
    #[serde(default = "default_bloom_threshold")]
    pub bloom_threshold: f64,
    #[serde(default = "default_zero")]
    pub bloom_intensity: AnimValue,
    #[serde(default = "default_zero")]
    pub vignette: AnimValue,
    #[serde(default = "default_zero")]
    pub film_grain: AnimValue,
    #[serde(default = "default_one")]
    pub exposure: AnimValue,
    #[serde(default = "default_contrast")]
    pub contrast: AnimValue,
    #[serde(default = "default_one")]
    pub saturation: AnimValue,
    /// Warm documentary tungsten tint in `[-1.0, 1.0]`.
    #[serde(default = "default_zero")]
    pub warmth: AnimValue,
    /// Subtle radial lens chromatic aberration in `[0.0, 1.0]`.
    #[serde(default = "default_zero")]
    pub chromatic_aberration: AnimValue,
    /// Depth-based Screen-Space Contact Ambient Occlusion strength (`0.0` = off, `0.45` = natural contact shadows).
    #[serde(default = "default_ssao_strength")]
    pub ssao_strength: f64,
    /// Depth-based Contact SSAO sampling radius in world units (default `0.28`).
    #[serde(default = "default_ssao_radius")]
    pub ssao_radius: f64,
    /// Optional Cinema Grade, Vizvim Film Stock, AgX/OpenDRT, `.cube` 3D LUT, VHS, & Editorial config.
    #[serde(default)]
    pub grade: Option<crate::grade::CinemaGradeConfig>,
}

fn default_ssao_strength() -> f64 {
    0.42
}

fn default_ssao_radius() -> f64 {
    0.28
}

impl Default for PostFxConfig {
    fn default() -> Self {
        Self {
            dof_enabled: true,
            dof_max_blur: default_dof_max_blur(),
            motion_blur_shutter: default_zero(),
            bloom_threshold: default_bloom_threshold(),
            bloom_intensity: AnimValue::Constant(0.28),
            vignette: AnimValue::Constant(0.32),
            film_grain: AnimValue::Constant(0.035),
            exposure: default_one(),
            contrast: default_contrast(),
            saturation: default_one(),
            warmth: AnimValue::Constant(0.08),
            chromatic_aberration: AnimValue::Constant(0.08),
            ssao_strength: default_ssao_strength(),
            ssao_radius: default_ssao_radius(),
            grade: None,
        }
    }
}

/// Common animated 3D transform + PBR material shared by `CinemaObject` entries.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Transform3D {
    #[serde(default = "default_zero3")]
    pub position: [AnimValue; 3],
    #[serde(default = "default_zero3")]
    pub rotation_deg: [AnimValue; 3],
    #[serde(default = "default_scale3")]
    pub scale: [AnimValue; 3],
}

impl Default for Transform3D {
    fn default() -> Self {
        Self {
            position: default_zero3(),
            rotation_deg: default_zero3(),
            scale: default_scale3(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MaterialPbr {
    #[serde(default = "default_white_color")]
    pub color: ColorTrack,
    #[serde(default = "default_metallic")]
    pub metallic: f32,
    #[serde(default = "default_roughness")]
    pub roughness: f32,
    #[serde(default)]
    pub emissive: Option<ColorTrack>,
    #[serde(default = "default_zero")]
    pub emissive_strength: AnimValue,
    #[serde(default)]
    pub rim_color: Option<ColorTrack>,
    #[serde(default = "default_zero")]
    pub rim_strength: AnimValue,
    #[serde(default = "default_one")]
    pub opacity: AnimValue,
    /// Optional texture URI (`asset://...`, `procedural://...`, or file path).
    #[serde(default)]
    pub texture: Option<String>,
    /// Optional tangent-space normal map URI (`asset://...` or path).
    #[serde(default)]
    pub normal_texture: Option<String>,
    /// Optional glTF ORM/Metallic-Roughness map URI (`R=AO, G=Roughness, B=Metallic`).
    #[serde(default)]
    pub mr_texture: Option<String>,
    /// When true, renders unlit (ideal for glowing neon signs or clean backlit archival plates).
    #[serde(default)]
    pub unlit: bool,
}

impl Default for MaterialPbr {
    fn default() -> Self {
        Self {
            color: default_white_color(),
            metallic: default_metallic(),
            roughness: default_roughness(),
            emissive: None,
            emissive_strength: default_zero(),
            rim_color: None,
            rim_strength: default_zero(),
            opacity: default_one(),
            texture: None,
            normal_texture: None,
            mr_texture: None,
            unlit: false,
        }
    }
}

/// Declarative 2.5D/3D cinema scene object rendered by the headless `wgpu` PBR sub-pass.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CinemaObject {
    #[serde(default)]
    pub id: Option<String>,
    #[serde(default)]
    pub visible_range: Option<[u32; 2]>,
    #[serde(default)]
    pub transform: Transform3D,
    #[serde(default)]
    pub material: MaterialPbr,
    #[serde(flatten)]
    pub kind: CinemaObjectKind,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum CinemaObjectKind {
    /// 2.5D textured quad (archival cutout, Polaroid card, tilted vintage map, neon wall, studio window).
    Plane3d {
        #[serde(default = "default_two")]
        width: f32,
        #[serde(default = "default_two")]
        height: f32,
        /// Optional Polaroid white/cream photo mat rendered behind the image quad.
        #[serde(default)]
        polaroid_border: bool,
    },
    /// 3D solid box (table, engine block, plinth, steel frame).
    Box3d {
        #[serde(default = "default_one_f32")]
        width: f32,
        #[serde(default = "default_one_f32")]
        height: f32,
        #[serde(default = "default_one_f32")]
        depth: f32,
    },
    /// 3D cylinder (shaft, piston, metallic coin, brake rotor, wheel).
    Cylinder3d {
        #[serde(default = "default_half_f32")]
        radius: f32,
        #[serde(default = "default_one_f32")]
        height: f32,
        #[serde(default = "default_segments")]
        segments: u32,
    },
    /// 3D mechanical clutch plate / slotted metallic annulus with real center & radial apertures
    /// (supports camera fly-through transitions!).
    Disc3d {
        #[serde(default = "default_one_f32")]
        outer_radius: f32,
        #[serde(default = "default_inner_r")]
        inner_radius: f32,
        #[serde(default = "default_disc_thick")]
        thickness: f32,
        #[serde(default = "default_slots")]
        slots: u32,
        #[serde(default = "default_segments")]
        segments: u32,
    },
    /// 3D toothed mechanical gear.
    Gear3d {
        #[serde(default = "default_one_f32")]
        outer_radius: f32,
        #[serde(default = "default_inner_r")]
        inner_radius: f32,
        #[serde(default = "default_disc_thick")]
        thickness: f32,
        #[serde(default = "default_teeth")]
        teeth: u32,
    },
    /// Animated pair of sliding weathered steel factory doors (`open: 0.0` closed -> `1.0` open).
    DoorPair3d {
        #[serde(default = "default_door_w")]
        total_width: f32,
        #[serde(default = "default_door_h")]
        height: f32,
        #[serde(default = "default_disc_thick")]
        thickness: f32,
        #[serde(default = "default_zero")]
        open: AnimValue,
        #[serde(default)]
        left_texture: Option<String>,
        #[serde(default)]
        right_texture: Option<String>,
    },
    /// Animated glowing ember/spark streaks bursting radially from a spinning disc or weld point.
    SparkEmitter3d {
        #[serde(default = "default_spark_count")]
        count: u32,
        #[serde(default = "default_one_f32")]
        radius: f32,
        #[serde(default = "default_one_f32")]
        speed: f32,
        #[serde(default = "default_spark_len")]
        streak_length: f32,
        #[serde(default = "default_spark_seed")]
        seed: u64,
    },
    /// Binary glTF 2.0 (`.glb`) 3D mesh (with embedded PBR textures, node hierarchy & keyframe animations)
    /// loaded from `asset://` or disk.
    GltfMesh {
        src: String,
        /// Optional bounding-box max-extent normalization (world units) so arbitrary `.glb` scales fit predictably.
        #[serde(default)]
        auto_fit_size: Option<f32>,
        /// When true (with `auto_fit_size`), shifts Y so the model's bottom rests cleanly at local `y = 0`.
        #[serde(default)]
        ground_bottom: bool,
        /// Optional glTF 2.0 animation clip index to evaluate (`None` = static rest pose).
        #[serde(default)]
        anim_clip: Option<usize>,
        /// Playback speed multiplier for glTF 2.0 keyframe animations (default `1.0`).
        #[serde(default = "default_one_f32")]
        anim_speed: f32,
        /// Whether glTF 2.0 keyframe animations loop past clip duration (default `true`).
        #[serde(default = "default_true")]
        anim_loop: bool,
    },
}

fn default_two() -> f32 {
    2.0
}
fn default_one_f32() -> f32 {
    1.0
}
fn default_half_f32() -> f32 {
    0.5
}
fn default_inner_r() -> f32 {
    0.34
}
fn default_disc_thick() -> f32 {
    0.10
}
fn default_door_w() -> f32 {
    3.6
}
fn default_door_h() -> f32 {
    5.4
}
fn default_spark_len() -> f32 {
    0.26
}
fn default_spark_seed() -> u64 {
    1963
}

/// Complete per-scene 2.5D/3D cinema rig + optical post-FX specification.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CinemaConfig {
    #[serde(default)]
    pub camera: Camera3D,
    #[serde(default)]
    pub lights: Vec<Light3D>,
    #[serde(default)]
    pub objects: Vec<CinemaObject>,
    #[serde(default)]
    pub post_fx: PostFxConfig,
    #[serde(default = "default_ambient_color")]
    pub ambient_color: ColorTrack,
    #[serde(default = "default_ambient_strength")]
    pub ambient_strength: f64,
    #[serde(default)]
    pub fog_color: Option<ColorTrack>,
    #[serde(default)]
    pub fog_density: f64,
    /// Optional equirectangular environment HDRI / studio reflection map (`procedural://hdri_workshop`, `asset://...`, or image path).
    #[serde(default)]
    pub env_hdri: Option<String>,
    /// Environment IBL reflection intensity multiplier (default `1.0`).
    #[serde(default = "default_env_intensity")]
    pub env_intensity: f64,
}

fn default_env_intensity() -> f64 {
    1.0
}

impl Default for CinemaConfig {
    fn default() -> Self {
        Self {
            camera: Camera3D::default(),
            lights: Vec::new(),
            objects: Vec::new(),
            post_fx: PostFxConfig::default(),
            ambient_color: default_ambient_color(),
            ambient_strength: default_ambient_strength(),
            fog_color: None,
            fog_density: 0.0,
            env_hdri: None,
            env_intensity: default_env_intensity(),
        }
    }
}

// ---------------------------------------------------------------------------
// Pure-Rust 3D Math (Column-Major 4x4 Matrices matching WGSL mat4x4<f32>)
// ---------------------------------------------------------------------------

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
pub struct Vertex3D {
    pub pos: [f32; 3],
    pub normal: [f32; 3],
    pub uv: [f32; 2],
}

#[derive(Debug, Clone)]
pub struct MeshData {
    pub vertices: Vec<Vertex3D>,
    pub indices: Vec<u32>,
}

#[derive(Debug, Clone, Copy)]
pub struct Vec3(pub [f32; 3]);

impl Vec3 {
    pub const fn new(x: f32, y: f32, z: f32) -> Self {
        Self([x, y, z])
    }
    pub fn sub(self, o: Self) -> Self {
        Self([self.0[0] - o.0[0], self.0[1] - o.0[1], self.0[2] - o.0[2]])
    }
    pub fn add(self, o: Self) -> Self {
        Self([self.0[0] + o.0[0], self.0[1] + o.0[1], self.0[2] + o.0[2]])
    }
    pub fn scale(self, s: f32) -> Self {
        Self([self.0[0] * s, self.0[1] * s, self.0[2] * s])
    }
    pub fn dot(self, o: Self) -> f32 {
        self.0[0] * o.0[0] + self.0[1] * o.0[1] + self.0[2] * o.0[2]
    }
    pub fn cross(self, o: Self) -> Self {
        Self([
            self.0[1] * o.0[2] - self.0[2] * o.0[1],
            self.0[2] * o.0[0] - self.0[0] * o.0[2],
            self.0[0] * o.0[1] - self.0[1] * o.0[0],
        ])
    }
    pub fn len(self) -> f32 {
        self.dot(self).sqrt()
    }
    pub fn normalize(self) -> Self {
        let l = self.len();
        if l > 1e-6 {
            self.scale(1.0 / l)
        } else {
            Self([0.0, 1.0, 0.0])
        }
    }
}

/// Column-major 4x4 matrix (`cols[col][row]`), matching WGSL memory layout directly.
#[derive(Debug, Clone, Copy)]
pub struct Mat4(pub [[f32; 4]; 4]);

impl Mat4 {
    pub const IDENTITY: Self = Self([
        [1.0, 0.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [0.0, 0.0, 0.0, 1.0],
    ]);

    pub fn mul(self, rhs: Self) -> Self {
        let mut out = [[0.0_f32; 4]; 4];
        for c in 0..4 {
            for r in 0..4 {
                out[c][r] = self.0[0][r] * rhs.0[c][0]
                    + self.0[1][r] * rhs.0[c][1]
                    + self.0[2][r] * rhs.0[c][2]
                    + self.0[3][r] * rhs.0[c][3];
            }
        }
        Self(out)
    }

    pub fn translate(t: [f32; 3]) -> Self {
        Self([
            [1.0, 0.0, 0.0, 0.0],
            [0.0, 1.0, 0.0, 0.0],
            [0.0, 0.0, 1.0, 0.0],
            [t[0], t[1], t[2], 1.0],
        ])
    }

    pub fn scale(s: [f32; 3]) -> Self {
        Self([
            [s[0], 0.0, 0.0, 0.0],
            [0.0, s[1], 0.0, 0.0],
            [0.0, 0.0, s[2], 0.0],
            [0.0, 0.0, 0.0, 1.0],
        ])
    }

    pub fn rotate_x(rad: f32) -> Self {
        let (s, c) = rad.sin_cos();
        Self([
            [1.0, 0.0, 0.0, 0.0],
            [0.0, c, s, 0.0],
            [0.0, -s, c, 0.0],
            [0.0, 0.0, 0.0, 1.0],
        ])
    }

    pub fn rotate_y(rad: f32) -> Self {
        let (s, c) = rad.sin_cos();
        Self([
            [c, 0.0, -s, 0.0],
            [0.0, 1.0, 0.0, 0.0],
            [s, 0.0, c, 0.0],
            [0.0, 0.0, 0.0, 1.0],
        ])
    }

    pub fn rotate_z(rad: f32) -> Self {
        let (s, c) = rad.sin_cos();
        Self([
            [c, s, 0.0, 0.0],
            [-s, c, 0.0, 0.0],
            [0.0, 0.0, 1.0, 0.0],
            [0.0, 0.0, 0.0, 1.0],
        ])
    }

    pub fn trs(pos: [f32; 3], rot_deg: [f32; 3], scale: [f32; 3]) -> Self {
        Self::translate(pos)
            .mul(Self::rotate_y(rot_deg[1].to_radians()))
            .mul(Self::rotate_x(rot_deg[0].to_radians()))
            .mul(Self::rotate_z(rot_deg[2].to_radians()))
            .mul(Self::scale(scale))
    }

    /// Right-handed look-at view matrix with camera roll around the forward axis.
    pub fn look_at_rh(eye: Vec3, target: Vec3, roll_deg: f32) -> Self {
        let f = target.sub(eye).normalize();
        let mut world_up = Vec3::new(0.0, 1.0, 0.0);
        if f.dot(world_up).abs() > 0.995 {
            world_up = Vec3::new(0.0, 0.0, -1.0);
        }
        let s0 = f.cross(world_up).normalize();
        let u0 = s0.cross(f);
        let (sr, cr) = roll_deg.to_radians().sin_cos();
        let s = s0.scale(cr).add(u0.scale(sr));
        let u = u0.scale(cr).sub(s0.scale(sr));

        Self([
            [s.0[0], u.0[0], -f.0[0], 0.0],
            [s.0[1], u.0[1], -f.0[1], 0.0],
            [s.0[2], u.0[2], -f.0[2], 0.0],
            [-s.dot(eye), -u.dot(eye), f.dot(eye), 1.0],
        ])
    }

    /// Right-handed perspective projection for `wgpu` NDC `z in [0, 1]`.
    pub fn perspective_rh(fov_y_deg: f32, aspect: f32, z_near: f32, z_far: f32) -> Self {
        let f = 1.0 / (fov_y_deg.clamp(8.0, 140.0).to_radians() * 0.5).tan();
        let nf = 1.0 / (z_near - z_far);
        Self([
            [f / aspect.max(1e-4), 0.0, 0.0, 0.0],
            [0.0, f, 0.0, 0.0],
            [0.0, 0.0, z_far * nf, -1.0],
            [0.0, 0.0, z_far * z_near * nf, 0.0],
        ])
    }

    /// Right-handed orthographic projection for `wgpu` NDC `z in [0, 1]` (used for key-light shadow maps).
    pub fn orthographic_rh(
        left: f32,
        right: f32,
        bottom: f32,
        top: f32,
        z_near: f32,
        z_far: f32,
    ) -> Self {
        let rl = 1.0 / (right - left).max(1e-5);
        let tb = 1.0 / (top - bottom).max(1e-5);
        let fn_inv = 1.0 / (z_near - z_far);
        Self([
            [2.0 * rl, 0.0, 0.0, 0.0],
            [0.0, 2.0 * tb, 0.0, 0.0],
            [0.0, 0.0, fn_inv, 0.0],
            [-(right + left) * rl, -(top + bottom) * tb, z_near * fn_inv, 1.0],
        ])
    }

    /// Convert glTF quaternion `[x, y, z, w]` to column-major rotation matrix.
    pub fn from_quat(q: [f32; 4]) -> Self {
        let len = (q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]).sqrt();
        let (x, y, z, w) = if len > 1e-6 {
            (q[0] / len, q[1] / len, q[2] / len, q[3] / len)
        } else {
            (0.0, 0.0, 0.0, 1.0)
        };
        let xx = x * x;
        let yy = y * y;
        let zz = z * z;
        let xy = x * y;
        let xz = x * z;
        let yz = y * z;
        let wx = w * x;
        let wy = w * y;
        let wz = w * z;
        Self([
            [1.0 - 2.0 * (yy + zz), 2.0 * (xy + wz), 2.0 * (xz - wy), 0.0],
            [2.0 * (xy - wz), 1.0 - 2.0 * (xx + zz), 2.0 * (yz + wx), 0.0],
            [2.0 * (xz + wy), 2.0 * (yz - wx), 1.0 - 2.0 * (xx + yy), 0.0],
            [0.0, 0.0, 0.0, 1.0],
        ])
    }

    /// Transform a direction/normal using the exact 3x3 cofactor (inverse-transpose) matrix.
    pub fn transform_normal(self, n: [f32; 3]) -> [f32; 3] {
        let c0 = Vec3([self.0[0][0], self.0[0][1], self.0[0][2]]);
        let c1 = Vec3([self.0[1][0], self.0[1][1], self.0[1][2]]);
        let c2 = Vec3([self.0[2][0], self.0[2][1], self.0[2][2]]);
        let r0 = c1.cross(c2);
        let r1 = c2.cross(c0);
        let r2 = c0.cross(c1);
        let out = Vec3([
            r0.0[0] * n[0] + r1.0[0] * n[1] + r2.0[0] * n[2],
            r0.0[1] * n[0] + r1.0[1] * n[1] + r2.0[1] * n[2],
            r0.0[2] * n[0] + r1.0[2] * n[1] + r2.0[2] * n[2],
        ]);
        out.normalize().0
    }

    pub fn transform_point(self, p: [f32; 3]) -> [f32; 3] {
        [
            self.0[0][0] * p[0] + self.0[1][0] * p[1] + self.0[2][0] * p[2] + self.0[3][0],
            self.0[0][1] * p[0] + self.0[1][1] * p[1] + self.0[2][1] * p[2] + self.0[3][1],
            self.0[0][2] * p[0] + self.0[1][2] * p[1] + self.0[2][2] * p[2] + self.0[3][2],
        ]
    }

    /// Compute the exact inverse of this column-major 4x4 matrix via partial-pivoting Gauss-Jordan
    /// elimination in `f64`, returning `None` if singular.
    pub fn inverse(self) -> Option<Self> {
        let mut aug = [[0.0_f64; 8]; 4];
        for r in 0..4 {
            for c in 0..4 {
                aug[r][c] = self.0[c][r] as f64;
            }
            aug[r][4 + r] = 1.0;
        }
        for col in 0..4 {
            let mut pivot_row = col;
            let mut max_abs = aug[col][col].abs();
            for (r, row) in aug.iter().enumerate().skip(col + 1) {
                let v = row[col].abs();
                if v > max_abs {
                    max_abs = v;
                    pivot_row = r;
                }
            }
            if max_abs < 1e-12 || !max_abs.is_finite() {
                return None;
            }
            if pivot_row != col {
                aug.swap(col, pivot_row);
            }
            let pivot = aug[col][col];
            for item in &mut aug[col] {
                *item /= pivot;
            }
            for r in 0..4 {
                if r == col {
                    continue;
                }
                let factor = aug[r][col];
                if factor.abs() > 0.0 {
                    for c in 0..8 {
                        aug[r][c] -= factor * aug[col][c];
                    }
                }
            }
        }
        let mut out = [[0.0_f32; 4]; 4];
        for c in 0..4 {
            for r in 0..4 {
                out[c][r] = aug[r][4 + c] as f32;
            }
        }
        Some(Self(out))
    }
}

/// Normalize a glTF quaternion `[x, y, z, w]`, falling back to identity `[0, 0, 0, 1]`.
pub fn quat_normalize(q: [f32; 4]) -> [f32; 4] {
    let len = (q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]).sqrt();
    if len > 1e-6 && len.is_finite() {
        [q[0] / len, q[1] / len, q[2] / len, q[3] / len]
    } else {
        [0.0, 0.0, 0.0, 1.0]
    }
}

/// Shortest-path spherical linear interpolation (SLERP) between unit quaternions `[x, y, z, w]`.
pub fn quat_slerp(a: [f32; 4], b: [f32; 4], t: f32) -> [f32; 4] {
    let qa = quat_normalize(a);
    let mut qb = quat_normalize(b);
    let mut dot = qa[0] * qb[0] + qa[1] * qb[1] + qa[2] * qb[2] + qa[3] * qb[3];
    if dot < 0.0 {
        dot = -dot;
        qb = [-qb[0], -qb[1], -qb[2], -qb[3]];
    }
    let u = t.clamp(0.0, 1.0);
    if dot > 0.9995 {
        return quat_normalize([
            qa[0] + u * (qb[0] - qa[0]),
            qa[1] + u * (qb[1] - qa[1]),
            qa[2] + u * (qb[2] - qa[2]),
            qa[3] + u * (qb[3] - qa[3]),
        ]);
    }
    let theta_0 = dot.clamp(-1.0, 1.0).acos();
    let sin_theta_0 = theta_0.sin();
    let theta = theta_0 * u;
    let s0 = (theta_0 - theta).sin() / sin_theta_0;
    let s1 = theta.sin() / sin_theta_0;
    quat_normalize([
        s0 * qa[0] + s1 * qb[0],
        s0 * qa[1] + s1 * qb[1],
        s0 * qa[2] + s1 * qb[2],
        s0 * qa[3] + s1 * qb[3],
    ])
}

/// Evaluated per-frame camera state with deterministic handheld micro-shake.
#[derive(Debug, Clone, Copy)]
pub struct EvaluatedCamera {
    pub eye: Vec3,
    pub target: Vec3,
    pub view: Mat4,
    pub proj: Mat4,
    pub view_proj: Mat4,
    pub focus_distance: f32,
    pub aperture: f32,
}

pub fn eval_camera(cam: &Camera3D, frame: f64, fps: f64, aspect: f32) -> EvaluatedCamera {
    let t = frame / fps.max(1.0);
    let shake = eval_anim(&cam.shake_amp, frame, fps) as f32;
    let freq = cam.shake_freq as f32;
    let sx = if shake.abs() > 1e-6 {
        shake * ((t as f32 * freq * TAU).sin() * 0.6 + (t as f32 * freq * 1.73 * TAU).cos() * 0.4)
    } else {
        0.0
    };
    let sy = if shake.abs() > 1e-6 {
        shake * ((t as f32 * freq * 1.31 * TAU).cos() * 0.6 + (t as f32 * freq * 2.11 * TAU).sin() * 0.4)
    } else {
        0.0
    };

    let eye = Vec3::new(
        eval_anim(&cam.position[0], frame, fps) as f32 + sx,
        eval_anim(&cam.position[1], frame, fps) as f32 + sy,
        eval_anim(&cam.position[2], frame, fps) as f32,
    );
    let target = Vec3::new(
        eval_anim(&cam.target[0], frame, fps) as f32 + sx * 0.25,
        eval_anim(&cam.target[1], frame, fps) as f32 + sy * 0.25,
        eval_anim(&cam.target[2], frame, fps) as f32,
    );
    let roll = eval_anim(&cam.roll_deg, frame, fps) as f32;
    let fov = eval_anim(&cam.fov_deg, frame, fps) as f32;
    let focus_distance = (eval_anim(&cam.focus_distance, frame, fps) as f32).max(0.15);
    let aperture = (eval_anim(&cam.aperture, frame, fps) as f32).clamp(0.0, 1.0);

    let view = Mat4::look_at_rh(eye, target, roll);
    let proj = Mat4::perspective_rh(fov, aspect, 0.08, 120.0);
    let view_proj = proj.mul(view);

    EvaluatedCamera {
        eye,
        target,
        view,
        proj,
        view_proj,
        focus_distance,
        aperture,
    }
}

pub fn eval_transform3d(tr: &Transform3D, frame: f64, fps: f64) -> Mat4 {
    let pos = [
        eval_anim(&tr.position[0], frame, fps) as f32,
        eval_anim(&tr.position[1], frame, fps) as f32,
        eval_anim(&tr.position[2], frame, fps) as f32,
    ];
    let rot = [
        eval_anim(&tr.rotation_deg[0], frame, fps) as f32,
        eval_anim(&tr.rotation_deg[1], frame, fps) as f32,
        eval_anim(&tr.rotation_deg[2], frame, fps) as f32,
    ];
    let scale = [
        eval_anim(&tr.scale[0], frame, fps) as f32,
        eval_anim(&tr.scale[1], frame, fps) as f32,
        eval_anim(&tr.scale[2], frame, fps) as f32,
    ];
    Mat4::trs(pos, rot, scale)
}

pub fn eval_color_rgb(track: &ColorTrack, frame: f64) -> [f32; 4] {
    let c = eval_color_rgba(track, frame);
    [c.r, c.g, c.b, c.a]
}

// ---------------------------------------------------------------------------
// Procedural 3D PBR Mesh Generators
// ---------------------------------------------------------------------------

pub fn build_plane_mesh(width: f32, height: f32) -> MeshData {
    let hw = width * 0.5;
    let hh = height * 0.5;
    let vertices = vec![
        Vertex3D { pos: [-hw, -hh, 0.0], normal: [0.0, 0.0, 1.0], uv: [0.0, 1.0] },
        Vertex3D { pos: [hw, -hh, 0.0], normal: [0.0, 0.0, 1.0], uv: [1.0, 1.0] },
        Vertex3D { pos: [hw, hh, 0.0], normal: [0.0, 0.0, 1.0], uv: [1.0, 0.0] },
        Vertex3D { pos: [-hw, hh, 0.0], normal: [0.0, 0.0, 1.0], uv: [0.0, 0.0] },
    ];
    let indices = vec![0, 1, 2, 0, 2, 3];
    MeshData { vertices, indices }
}

pub fn build_box_mesh(width: f32, height: f32, depth: f32) -> MeshData {
    let hx = width * 0.5;
    let hy = height * 0.5;
    let hz = depth * 0.5;
    let faces: [([f32; 3], [[f32; 3]; 4]); 6] = [
        ([0.0, 0.0, 1.0], [[-hx, -hy, hz], [hx, -hy, hz], [hx, hy, hz], [-hx, hy, hz]]),
        ([0.0, 0.0, -1.0], [[hx, -hy, -hz], [-hx, -hy, -hz], [-hx, hy, -hz], [hx, hy, -hz]]),
        ([1.0, 0.0, 0.0], [[hx, -hy, hz], [hx, -hy, -hz], [hx, hy, -hz], [hx, hy, hz]]),
        ([-1.0, 0.0, 0.0], [[-hx, -hy, -hz], [-hx, -hy, hz], [-hx, hy, hz], [-hx, hy, -hz]]),
        ([0.0, 1.0, 0.0], [[-hx, hy, hz], [hx, hy, hz], [hx, hy, -hz], [-hx, hy, -hz]]),
        ([0.0, -1.0, 0.0], [[-hx, -hy, -hz], [hx, -hy, -hz], [hx, -hy, hz], [-hx, -hy, hz]]),
    ];
    let uvs = [[0.0, 1.0], [1.0, 1.0], [1.0, 0.0], [0.0, 0.0]];
    let mut vertices = Vec::with_capacity(24);
    let mut indices = Vec::with_capacity(36);
    for (n, corners) in faces {
        let base = vertices.len() as u32;
        for (c, uv) in corners.into_iter().zip(uvs) {
            vertices.push(Vertex3D { pos: c, normal: n, uv });
        }
        indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }
    MeshData { vertices, indices }
}

pub fn build_cylinder_mesh(radius: f32, height: f32, segments: u32) -> MeshData {
    let segs = segments.clamp(8, 128);
    let hh = height * 0.5;
    let mut vertices = Vec::new();
    let mut indices = Vec::new();

    // Side wall
    for i in 0..=segs {
        let u = i as f32 / segs as f32;
        let a = u * TAU;
        let (sa, ca) = a.sin_cos();
        let n = [ca, 0.0, sa];
        vertices.push(Vertex3D { pos: [radius * ca, -hh, radius * sa], normal: n, uv: [u, 1.0] });
        vertices.push(Vertex3D { pos: [radius * ca, hh, radius * sa], normal: n, uv: [u, 0.0] });
    }
    for i in 0..segs {
        let b = i * 2;
        indices.extend_from_slice(&[b, b + 2, b + 3, b, b + 3, b + 1]);
    }

    // Top & bottom caps
    for (y, ny, flip) in [(hh, 1.0_f32, false), (-hh, -1.0_f32, true)] {
        let center_idx = vertices.len() as u32;
        vertices.push(Vertex3D { pos: [0.0, y, 0.0], normal: [0.0, ny, 0.0], uv: [0.5, 0.5] });
        for i in 0..=segs {
            let a = (i as f32 / segs as f32) * TAU;
            let (sa, ca) = a.sin_cos();
            vertices.push(Vertex3D {
                pos: [radius * ca, y, radius * sa],
                normal: [0.0, ny, 0.0],
                uv: [0.5 + 0.5 * ca, 0.5 + 0.5 * sa],
            });
        }
        for i in 0..segs {
            let v0 = center_idx + 1 + i;
            let v1 = center_idx + 2 + i;
            if flip {
                indices.extend_from_slice(&[center_idx, v0, v1]);
            } else {
                indices.extend_from_slice(&[center_idx, v1, v0]);
            }
        }
    }

    MeshData { vertices, indices }
}

/// Build a 3D mechanical clutch plate / slotted metallic annulus lying in the XY plane
/// (facing +Z, centered at origin) with a real hollow center bore, planar radial UVs for
/// lathe-turned PBR maps, chamfered edge bevels, and optional radial spoke slots.
pub fn build_slotted_disc_mesh(
    outer_radius: f32,
    inner_radius: f32,
    thickness: f32,
    slots: u32,
    segments: u32,
) -> MeshData {
    let segs = segments.clamp(16, 128);
    let r_out = outer_radius.max(0.05);
    let r_in = inner_radius.clamp(0.02, r_out * 0.88);
    let hz = thickness.max(0.01) * 0.5;
    let bev_r = (thickness * 0.24).min((r_out - r_in) * 0.08);
    let bev_z = (thickness * 0.20).min(hz * 0.42);
    let mid_r_lo = r_in + (r_out - r_in) * 0.22;
    let mid_r_hi = r_in + (r_out - r_in) * 0.68;

    let mut vertices = Vec::new();
    let mut indices = Vec::new();

    let radial_uv = |p: [f32; 3]| -> [f32; 2] {
        [0.5 + 0.5 * (p[0] / r_out), 0.5 - 0.5 * (p[1] / r_out)]
    };

    let push_quad_uv = |verts: &mut Vec<Vertex3D>,
                        idxs: &mut Vec<u32>,
                        p: [[f32; 3]; 4],
                        n: [[f32; 3]; 4],
                        uv: [[f32; 2]; 4]| {
        let base = verts.len() as u32;
        for k in 0..4 {
            verts.push(Vertex3D {
                pos: p[k],
                normal: n[k],
                uv: uv[k],
            });
        }
        idxs.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    };

    let push_ring_sector = |verts: &mut Vec<Vertex3D>,
                            idxs: &mut Vec<u32>,
                            r0: f32,
                            r1: f32,
                            a0: f32,
                            a1: f32,
                            bevel_outer: bool,
                            bevel_inner: bool| {
        let (s0, c0) = a0.sin_cos();
        let (s1, c1) = a1.sin_cos();
        let u0 = a0 / TAU;
        let u1 = a1 / TAU;
        let r0_face = if bevel_inner { (r0 + bev_r).min(r1 - 1e-4) } else { r0 };
        let r1_face = if bevel_outer { (r1 - bev_r).max(r0_face + 1e-4) } else { r1 };
        let hz_wall = if bevel_outer || bevel_inner { hz - bev_z } else { hz };

        // Front (+Z) with planar radial UVs
        let fp = [
            [r0_face * c0, r0_face * s0, hz],
            [r1_face * c0, r1_face * s0, hz],
            [r1_face * c1, r1_face * s1, hz],
            [r0_face * c1, r0_face * s1, hz],
        ];
        push_quad_uv(
            verts,
            idxs,
            fp,
            [[0.0, 0.0, 1.0]; 4],
            [radial_uv(fp[0]), radial_uv(fp[1]), radial_uv(fp[2]), radial_uv(fp[3])],
        );

        // Back (-Z) with planar radial UVs
        let bp = [
            [r0_face * c1, r0_face * s1, -hz],
            [r1_face * c1, r1_face * s1, -hz],
            [r1_face * c0, r1_face * s0, -hz],
            [r0_face * c0, r0_face * s0, -hz],
        ];
        push_quad_uv(
            verts,
            idxs,
            bp,
            [[0.0, 0.0, -1.0]; 4],
            [radial_uv(bp[0]), radial_uv(bp[1]), radial_uv(bp[2]), radial_uv(bp[3])],
        );

        // Outer wall + optional 45-deg chamfers (smooth cylindrical vertex normals!)
        let z_out = if bevel_outer { hz_wall } else { hz };
        push_quad_uv(
            verts,
            idxs,
            [
                [r1 * c0, r1 * s0, -z_out],
                [r1 * c0, r1 * s0, z_out],
                [r1 * c1, r1 * s1, z_out],
                [r1 * c1, r1 * s1, -z_out],
            ],
            [
                [c0, s0, 0.0],
                [c0, s0, 0.0],
                [c1, s1, 0.0],
                [c1, s1, 0.0],
            ],
            [[u0, 0.0], [u0, 1.0], [u1, 1.0], [u1, 0.0]],
        );
        if bevel_outer {
            let k = std::f32::consts::FRAC_1_SQRT_2;
            push_quad_uv(
                verts,
                idxs,
                [
                    [r1_face * c0, r1_face * s0, hz],
                    [r1 * c0, r1 * s0, z_out],
                    [r1 * c1, r1 * s1, z_out],
                    [r1_face * c1, r1_face * s1, hz],
                ],
                [
                    [c0 * k, s0 * k, k],
                    [c0 * k, s0 * k, k],
                    [c1 * k, s1 * k, k],
                    [c1 * k, s1 * k, k],
                ],
                [[u0, 0.0], [u0, 0.2], [u1, 0.2], [u1, 0.0]],
            );
            push_quad_uv(
                verts,
                idxs,
                [
                    [r1 * c0, r1 * s0, -z_out],
                    [r1_face * c0, r1_face * s0, -hz],
                    [r1_face * c1, r1_face * s1, -hz],
                    [r1 * c1, r1 * s1, -z_out],
                ],
                [
                    [c0 * k, s0 * k, -k],
                    [c0 * k, s0 * k, -k],
                    [c1 * k, s1 * k, -k],
                    [c1 * k, s1 * k, -k],
                ],
                [[u0, 0.8], [u0, 1.0], [u1, 1.0], [u1, 0.8]],
            );
        }

        // Inner wall + optional chamfers
        let z_in = if bevel_inner { hz_wall } else { hz };
        push_quad_uv(
            verts,
            idxs,
            [
                [r0 * c1, r0 * s1, -z_in],
                [r0 * c1, r0 * s1, z_in],
                [r0 * c0, r0 * s0, z_in],
                [r0 * c0, r0 * s0, -z_in],
            ],
            [
                [-c1, -s1, 0.0],
                [-c1, -s1, 0.0],
                [-c0, -s0, 0.0],
                [-c0, -s0, 0.0],
            ],
            [[u1, 0.0], [u1, 1.0], [u0, 1.0], [u0, 0.0]],
        );
        if bevel_inner {
            let k = std::f32::consts::FRAC_1_SQRT_2;
            push_quad_uv(
                verts,
                idxs,
                [
                    [r0 * c1, r0 * s1, z_in],
                    [r0_face * c1, r0_face * s1, hz],
                    [r0_face * c0, r0_face * s0, hz],
                    [r0 * c0, r0 * s0, z_in],
                ],
                [
                    [-c1 * k, -s1 * k, k],
                    [-c1 * k, -s1 * k, k],
                    [-c0 * k, -s0 * k, k],
                    [-c0 * k, -s0 * k, k],
                ],
                [[u1, 0.0], [u1, 0.2], [u0, 0.2], [u0, 0.0]],
            );
        }
    };

    for i in 0..segs {
        let a0 = (i as f32 / segs as f32) * TAU;
        let a1 = ((i + 1) as f32 / segs as f32) * TAU;
        if slots == 0 {
            push_ring_sector(&mut vertices, &mut indices, r_in, r_out, a0, a1, true, true);
        } else {
            // Solid inner hub + solid outer friction ring + slotted middle spoke ring
            push_ring_sector(&mut vertices, &mut indices, r_in, mid_r_lo, a0, a1, false, true);
            push_ring_sector(&mut vertices, &mut indices, mid_r_hi, r_out, a0, a1, true, false);
            let slot_phase = (((i as f32 + 0.5) / segs as f32) * (slots as f32)).fract();
            if slot_phase < 0.42 {
                push_ring_sector(&mut vertices, &mut indices, mid_r_lo, mid_r_hi, a0, a1, false, false);
            }
        }
    }

    MeshData { vertices, indices }
}

/// Build a watertight 3D toothed gear lying in the XY plane with planar radial UVs & tooth flanks.
pub fn build_gear_mesh(outer_radius: f32, inner_radius: f32, thickness: f32, teeth: u32) -> MeshData {
    let t = teeth.clamp(6, 48);
    let segs = t * 4;
    let r_root = outer_radius * 0.84;
    let r_tip = outer_radius;
    let r_in = inner_radius.clamp(0.05, r_root * 0.85);
    let hz = thickness.max(0.02) * 0.5;
    let mut vertices = Vec::new();
    let mut indices = Vec::new();

    let radial_uv = |p: [f32; 3]| -> [f32; 2] {
        [0.5 + 0.5 * (p[0] / r_tip), 0.5 - 0.5 * (p[1] / r_tip)]
    };

    let push_quad = |verts: &mut Vec<Vertex3D>,
                     idxs: &mut Vec<u32>,
                     p0: [f32; 3],
                     p1: [f32; 3],
                     p2: [f32; 3],
                     p3: [f32; 3],
                     n: [f32; 3],
                     use_radial: bool| {
        let base = verts.len() as u32;
        let uvs = if use_radial {
            [radial_uv(p0), radial_uv(p1), radial_uv(p2), radial_uv(p3)]
        } else {
            [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]]
        };
        verts.push(Vertex3D { pos: p0, normal: n, uv: uvs[0] });
        verts.push(Vertex3D { pos: p1, normal: n, uv: uvs[1] });
        verts.push(Vertex3D { pos: p2, normal: n, uv: uvs[2] });
        verts.push(Vertex3D { pos: p3, normal: n, uv: uvs[3] });
        idxs.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    };

    for i in 0..segs {
        let a0 = (i as f32 / segs as f32) * TAU;
        let a1 = ((i + 1) as f32 / segs as f32) * TAU;
        let is_tip = (i % 4) < 2;
        let r_o = if is_tip { r_tip } else { r_root };
        let (s0, c0) = a0.sin_cos();
        let (s1, c1) = a1.sin_cos();
        let am = 0.5 * (a0 + a1);
        let (sm, cm) = am.sin_cos();

        push_quad(
            &mut vertices,
            &mut indices,
            [r_in * c0, r_in * s0, hz],
            [r_o * c0, r_o * s0, hz],
            [r_o * c1, r_o * s1, hz],
            [r_in * c1, r_in * s1, hz],
            [0.0, 0.0, 1.0],
            true,
        );
        push_quad(
            &mut vertices,
            &mut indices,
            [r_in * c1, r_in * s1, -hz],
            [r_o * c1, r_o * s1, -hz],
            [r_o * c0, r_o * s0, -hz],
            [r_in * c0, r_in * s0, -hz],
            [0.0, 0.0, -1.0],
            true,
        );
        push_quad(
            &mut vertices,
            &mut indices,
            [r_o * c0, r_o * s0, -hz],
            [r_o * c0, r_o * s0, hz],
            [r_o * c1, r_o * s1, hz],
            [r_o * c1, r_o * s1, -hz],
            [cm, sm, 0.0],
            false,
        );
        push_quad(
            &mut vertices,
            &mut indices,
            [r_in * c1, r_in * s1, -hz],
            [r_in * c1, r_in * s1, hz],
            [r_in * c0, r_in * s0, hz],
            [r_in * c0, r_in * s0, -hz],
            [-cm, -sm, 0.0],
            false,
        );
        // Watertight radial tooth flanks on leading (i%4 == 0) and trailing (i%4 == 1) edges
        if i % 4 == 0 {
            push_quad(
                &mut vertices,
                &mut indices,
                [r_root * c0, r_root * s0, -hz],
                [r_tip * c0, r_tip * s0, -hz],
                [r_tip * c0, r_tip * s0, hz],
                [r_root * c0, r_root * s0, hz],
                [s0, -c0, 0.0],
                false,
            );
        } else if i % 4 == 1 {
            push_quad(
                &mut vertices,
                &mut indices,
                [r_tip * c1, r_tip * s1, -hz],
                [r_root * c1, r_root * s1, -hz],
                [r_root * c1, r_root * s1, hz],
                [r_tip * c1, r_tip * s1, hz],
                [-s1, c1, 0.0],
                false,
            );
        }
    }

    MeshData { vertices, indices }
}

/// Build an animated ballistic radial burst of tapered incandescent 3D spark needles at time `t_sec`.
pub fn build_sparks_mesh(
    count: u32,
    radius: f32,
    speed: f32,
    streak_length: f32,
    seed: u64,
    t_sec: f32,
) -> MeshData {
    let n = count.clamp(1, 256);
    let mut vertices = Vec::with_capacity((n * 4) as usize);
    let mut indices = Vec::with_capacity((n * 6) as usize);

    for i in 0..n {
        let mut s = seed.wrapping_add((i as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15));
        s = (s ^ (s >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        let h0 = ((s >> 16) & 0xFFFF) as f32 / 65535.0;
        let h1 = ((s >> 32) & 0xFFFF) as f32 / 65535.0;
        let h2 = ((s >> 48) & 0xFFFF) as f32 / 65535.0;
        let s2 = (s ^ (s >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        let h3 = ((s2 >> 16) & 0xFFFF) as f32 / 65535.0;

        let life = (t_sec * speed.max(0.1) * (0.75 + 0.5 * h3) + h0).fract();
        let angle = h1 * TAU + t_sec * 1.1;
        let tilt = (h2 - 0.5) * 0.65;
        let dir0 = Vec3::new(angle.cos(), angle.sin() * 0.82 + 0.25, tilt).normalize();

        // Compact ballistic arc starting at the prop edge with downward gravity pull
        let v_init = dir0.scale(radius * (1.25 + 0.65 * h3));
        let gravity = -2.35;
        let p_head = dir0
            .scale(radius * 0.42)
            .add(v_init.scale(life))
            .add(Vec3::new(0.0, 0.5 * gravity * life * life, 0.0));
        let vel = v_init.add(Vec3::new(0.0, gravity * life, 0.0));
        let tangent = vel.normalize();
        // Cross with +Z (and fallback to +X) to produce a camera-facing ribbon perpendicular to travel
        let mut perp = tangent.cross(Vec3::new(0.0, 0.0, 1.0));
        if perp.len() < 1e-4 {
            perp = tangent.cross(Vec3::new(1.0, 0.0, 0.0));
        }
        perp = perp.normalize();

        let len = streak_length * (0.35 + 0.75 * (1.0 - life * 0.65)) * (0.65 + 0.55 * h3);
        let p_tail = p_head.sub(tangent.scale(len));
        let half_w_head = 0.0085 * (1.0 - life * 0.45);
        let half_w_tail = half_w_head * 0.38;

        // UV.x = 0 at cooling tail, 1 at incandescent head (matches procedural://spark_streak)
        let a = p_tail.sub(perp.scale(half_w_tail)).0;
        let b = p_tail.add(perp.scale(half_w_tail)).0;
        let c = p_head.add(perp.scale(half_w_head)).0;
        let d = p_head.sub(perp.scale(half_w_head)).0;

        let base = vertices.len() as u32;
        vertices.push(Vertex3D { pos: a, normal: [0.0, 0.0, 1.0], uv: [0.0, 0.0] });
        vertices.push(Vertex3D { pos: b, normal: [0.0, 0.0, 1.0], uv: [0.0, 1.0] });
        vertices.push(Vertex3D { pos: c, normal: [0.0, 0.0, 1.0], uv: [1.0, 1.0] });
        vertices.push(Vertex3D { pos: d, normal: [0.0, 0.0, 1.0], uv: [1.0, 0.0] });
        indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    }

    MeshData { vertices, indices }
}

// ---------------------------------------------------------------------------
// Zero-Extra-Dependency Binary glTF 2.0 (`.glb`) PBR Scene & Mesh Loader
// ---------------------------------------------------------------------------

/// Single node in a glTF 2.0 scene graph preserving rest TRS/matrix and parent-child hierarchy.
#[derive(Debug, Clone)]
pub struct GlbNode {
    pub name: Option<String>,
    pub parent: Option<usize>,
    pub children: Vec<usize>,
    pub mesh: Option<usize>,
    pub translation: [f32; 3],
    pub rotation: [f32; 4],
    pub scale: [f32; 3],
    pub raw_matrix: Option<Mat4>,
    pub rest_world: Mat4,
}

impl GlbNode {
    /// Compute this node's rest-pose local transform matrix.
    pub fn local_rest_matrix(&self) -> Mat4 {
        if let Some(m) = self.raw_matrix {
            m
        } else {
            Mat4::translate(self.translation)
                .mul(Mat4::from_quat(self.rotation))
                .mul(Mat4::scale(self.scale))
        }
    }
}

/// glTF 2.0 animation sampler interpolation mode.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GlbInterpolation {
    Linear,
    Step,
    CubicSpline,
}

/// glTF 2.0 animation channel target TRS property.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GlbAnimPath {
    Translation,
    Rotation,
    Scale,
}

/// Typed keyframe output samples for a glTF 2.0 animation channel.
#[derive(Debug, Clone)]
pub enum GlbAnimOutput {
    Vec3(Vec<[f32; 3]>),
    Quat(Vec<[f32; 4]>),
}

/// Single glTF 2.0 animation channel targeting one node's translation, rotation, or scale.
#[derive(Debug, Clone)]
pub struct GlbAnimChannel {
    pub target_node: usize,
    pub path: GlbAnimPath,
    pub interpolation: GlbInterpolation,
    pub times: Vec<f32>,
    pub values: GlbAnimOutput,
}

/// Parsed glTF 2.0 keyframe animation clip (`animations[i]`).
#[derive(Debug, Clone)]
pub struct GlbAnimation {
    pub name: Option<String>,
    pub duration_sec: f32,
    pub channels: Vec<GlbAnimChannel>,
}

/// One rendered primitive inside a parsed `.glb` scene, with its baked rest-pose mesh,
/// originating node reference, rest-pose transform, and PBR material.
#[derive(Debug, Clone)]
pub struct GlbPrimitive {
    pub mesh: MeshData,
    pub base_color_factor: [f32; 4],
    pub metallic_factor: f32,
    pub roughness_factor: f32,
    pub emissive_factor: [f32; 3],
    pub base_color_image_idx: Option<usize>,
    pub normal_image_idx: Option<usize>,
    pub mr_image_idx: Option<usize>,
    pub normal_scale: f32,
    /// Originating glTF `nodes[]` index (if the primitive was instanced via a scene graph node).
    pub node_index: Option<usize>,
    /// Rest-pose world transform baked into `mesh.vertices`.
    pub rest_world: Mat4,
    /// Inverse of `rest_world` for zero-upload per-frame delta transforms (`animated_world * rest_world_inv`).
    pub rest_world_inv: Mat4,
}

/// Full binary glTF 2.0 (`.glb`) scene including multi-primitive PBR materials, embedded images,
/// scene graph hierarchy, keyframe animations, and rest-pose AABB.
#[derive(Debug, Clone)]
pub struct GlbScene {
    pub primitives: Vec<GlbPrimitive>,
    /// Raw encoded image bytes (PNG/JPEG/WebP) indexed by glTF `images[]`.
    pub images: Vec<Vec<u8>>,
    pub bounds_min: [f32; 3],
    pub bounds_max: [f32; 3],
    /// Parsed glTF 2.0 `nodes[]` hierarchy with rest transforms.
    pub nodes: Vec<GlbNode>,
    /// Parsed glTF 2.0 `animations[]` keyframe clips.
    pub animations: Vec<GlbAnimation>,
}

fn resolve_node_world(
    idx: usize,
    nodes: &[GlbNode],
    locals: &[Mat4],
    memo: &mut [Option<Mat4>],
    depth: usize,
) -> Mat4 {
    if let Some(m) = memo[idx] {
        return m;
    }
    if depth > 64 {
        return locals[idx];
    }
    let world = match nodes[idx].parent {
        Some(p) if p < nodes.len() && p != idx => {
            let pm = resolve_node_world(p, nodes, locals, memo, depth + 1);
            pm.mul(locals[idx])
        }
        _ => locals[idx],
    };
    memo[idx] = Some(world);
    world
}

fn sample_vec3_channel(times: &[f32], vals: &[[f32; 3]], interp: GlbInterpolation, t: f32) -> [f32; 3] {
    if times.is_empty() || vals.is_empty() {
        return [0.0, 0.0, 0.0];
    }
    let n = times.len();
    if interp == GlbInterpolation::CubicSpline && vals.len() >= n * 3 {
        if n == 1 || t <= times[0] {
            return vals[1];
        }
        if t >= times[n - 1] {
            return vals[(n - 1) * 3 + 1];
        }
        let idx = times.partition_point(|&tk| tk <= t).saturating_sub(1).min(n - 2);
        let dt = (times[idx + 1] - times[idx]).max(1e-6);
        let u = ((t - times[idx]) / dt).clamp(0.0, 1.0);
        let u2 = u * u;
        let u3 = u2 * u;
        let h00 = 2.0 * u3 - 3.0 * u2 + 1.0;
        let h10 = (u3 - 2.0 * u2 + u) * dt;
        let h01 = -2.0 * u3 + 3.0 * u2;
        let h11 = (u3 - u2) * dt;
        let v0 = vals[idx * 3 + 1];
        let b0 = vals[idx * 3 + 2];
        let a1 = vals[(idx + 1) * 3];
        let v1 = vals[(idx + 1) * 3 + 1];
        return [
            h00 * v0[0] + h10 * b0[0] + h01 * v1[0] + h11 * a1[0],
            h00 * v0[1] + h10 * b0[1] + h01 * v1[1] + h11 * a1[1],
            h00 * v0[2] + h10 * b0[2] + h01 * v1[2] + h11 * a1[2],
        ];
    }
    let max_idx = vals.len().min(n) - 1;
    if max_idx == 0 || t <= times[0] {
        return vals[0];
    }
    if t >= times[max_idx] {
        return vals[max_idx];
    }
    let idx = times[..=max_idx]
        .partition_point(|&tk| tk <= t)
        .saturating_sub(1)
        .min(max_idx - 1);
    if interp == GlbInterpolation::Step {
        return vals[idx];
    }
    let dt = (times[idx + 1] - times[idx]).max(1e-6);
    let u = ((t - times[idx]) / dt).clamp(0.0, 1.0);
    let a = vals[idx];
    let b = vals[idx + 1];
    [
        a[0] + (b[0] - a[0]) * u,
        a[1] + (b[1] - a[1]) * u,
        a[2] + (b[2] - a[2]) * u,
    ]
}

fn sample_quat_channel(times: &[f32], vals: &[[f32; 4]], interp: GlbInterpolation, t: f32) -> [f32; 4] {
    if times.is_empty() || vals.is_empty() {
        return [0.0, 0.0, 0.0, 1.0];
    }
    let n = times.len();
    if interp == GlbInterpolation::CubicSpline && vals.len() >= n * 3 {
        if n == 1 || t <= times[0] {
            return quat_normalize(vals[1]);
        }
        if t >= times[n - 1] {
            return quat_normalize(vals[(n - 1) * 3 + 1]);
        }
        let idx = times.partition_point(|&tk| tk <= t).saturating_sub(1).min(n - 2);
        let dt = (times[idx + 1] - times[idx]).max(1e-6);
        let u = ((t - times[idx]) / dt).clamp(0.0, 1.0);
        let u2 = u * u;
        let u3 = u2 * u;
        let h00 = 2.0 * u3 - 3.0 * u2 + 1.0;
        let h10 = (u3 - 2.0 * u2 + u) * dt;
        let h01 = -2.0 * u3 + 3.0 * u2;
        let h11 = (u3 - u2) * dt;
        let v0 = vals[idx * 3 + 1];
        let b0 = vals[idx * 3 + 2];
        let a1 = vals[(idx + 1) * 3];
        let v1 = vals[(idx + 1) * 3 + 1];
        return quat_normalize([
            h00 * v0[0] + h10 * b0[0] + h01 * v1[0] + h11 * a1[0],
            h00 * v0[1] + h10 * b0[1] + h01 * v1[1] + h11 * a1[1],
            h00 * v0[2] + h10 * b0[2] + h01 * v1[2] + h11 * a1[2],
            h00 * v0[3] + h10 * b0[3] + h01 * v1[3] + h11 * a1[3],
        ]);
    }
    let max_idx = vals.len().min(n) - 1;
    if max_idx == 0 || t <= times[0] {
        return quat_normalize(vals[0]);
    }
    if t >= times[max_idx] {
        return quat_normalize(vals[max_idx]);
    }
    let idx = times[..=max_idx]
        .partition_point(|&tk| tk <= t)
        .saturating_sub(1)
        .min(max_idx - 1);
    if interp == GlbInterpolation::Step {
        return quat_normalize(vals[idx]);
    }
    let dt = (times[idx + 1] - times[idx]).max(1e-6);
    let u = ((t - times[idx]) / dt).clamp(0.0, 1.0);
    quat_slerp(vals[idx], vals[idx + 1], u)
}

impl GlbScene {
    /// Compute a local normalization matrix that scales the model's longest dimension to `target_size`
    /// and centers X/Z (and optionally rests the bottom on `y = 0` when `ground_bottom` is true).
    pub fn auto_fit_matrix(&self, target_size: f32, ground_bottom: bool) -> Mat4 {
        let dx = (self.bounds_max[0] - self.bounds_min[0]).max(1e-5);
        let dy = (self.bounds_max[1] - self.bounds_min[1]).max(1e-5);
        let dz = (self.bounds_max[2] - self.bounds_min[2]).max(1e-5);
        let max_ext = dx.max(dy).max(dz);
        let s = target_size / max_ext;
        let cx = 0.5 * (self.bounds_min[0] + self.bounds_max[0]);
        let cy = if ground_bottom {
            self.bounds_min[1]
        } else {
            0.5 * (self.bounds_min[1] + self.bounds_max[1])
        };
        let cz = 0.5 * (self.bounds_min[2] + self.bounds_max[2]);
        Mat4::scale([s, s, s]).mul(Mat4::translate([-cx, -cy, -cz]))
    }

    /// Returns true if the parsed `.glb` contains at least one animation clip.
    pub fn has_animations(&self) -> bool {
        !self.animations.is_empty()
    }

    /// Duration in seconds of animation clip `clip_idx` (or `0.0` if out of range).
    pub fn animation_duration(&self, clip_idx: usize) -> f32 {
        self.animations
            .get(clip_idx)
            .map(|a| a.duration_sec)
            .unwrap_or(0.0)
    }

    /// Evaluate the full hierarchical animated world transform matrix for every node in `self.nodes`
    /// at timestamp `t_sec` for animation clip `clip_idx`.
    ///
    /// When `clip_idx` is out of range or has no channels, returns every node's rest-pose world matrix.
    pub fn eval_animated_node_matrices(
        &self,
        clip_idx: usize,
        t_sec: f32,
        loop_anim: bool,
    ) -> Vec<Mat4> {
        if self.nodes.is_empty() {
            return Vec::new();
        }
        let Some(clip) = self.animations.get(clip_idx) else {
            return self.nodes.iter().map(|n| n.rest_world).collect();
        };
        if clip.channels.is_empty() {
            return self.nodes.iter().map(|n| n.rest_world).collect();
        }

        let sample_t = if clip.duration_sec <= 1e-6 {
            0.0
        } else if loop_anim {
            t_sec.rem_euclid(clip.duration_sec)
        } else {
            t_sec.clamp(0.0, clip.duration_sec)
        };

        let n = self.nodes.len();
        let mut trans: Vec<[f32; 3]> = self.nodes.iter().map(|nd| nd.translation).collect();
        let mut rot: Vec<[f32; 4]> = self.nodes.iter().map(|nd| nd.rotation).collect();
        let mut scale: Vec<[f32; 3]> = self.nodes.iter().map(|nd| nd.scale).collect();
        let mut touched = vec![false; n];

        for ch in &clip.channels {
            if ch.target_node >= n || ch.times.is_empty() {
                continue;
            }
            match (ch.path, &ch.values) {
                (GlbAnimPath::Translation, GlbAnimOutput::Vec3(vals)) => {
                    trans[ch.target_node] = sample_vec3_channel(&ch.times, vals, ch.interpolation, sample_t);
                    touched[ch.target_node] = true;
                }
                (GlbAnimPath::Scale, GlbAnimOutput::Vec3(vals)) => {
                    scale[ch.target_node] = sample_vec3_channel(&ch.times, vals, ch.interpolation, sample_t);
                    touched[ch.target_node] = true;
                }
                (GlbAnimPath::Rotation, GlbAnimOutput::Quat(vals)) => {
                    rot[ch.target_node] = sample_quat_channel(&ch.times, vals, ch.interpolation, sample_t);
                    touched[ch.target_node] = true;
                }
                _ => {}
            }
        }

        let locals: Vec<Mat4> = (0..n)
            .map(|i| {
                if !touched[i]
                    && let Some(raw) = self.nodes[i].raw_matrix
                {
                    raw
                } else {
                    Mat4::translate(trans[i])
                        .mul(Mat4::from_quat(rot[i]))
                        .mul(Mat4::scale(scale[i]))
                }
            })
            .collect();

        let mut memo: Vec<Option<Mat4>> = vec![None; n];
        for i in 0..n {
            resolve_node_world(i, &self.nodes, &locals, &mut memo, 0);
        }
        memo.into_iter().map(|m| m.unwrap_or(Mat4::IDENTITY)).collect()
    }

    /// Compute the delta matrix `animated_world * inv(rest_world)` for primitive `prim_idx`
    /// from pre-evaluated node world matrices (`eval_animated_node_matrices`), keeping static
    /// rest-pose GPU VBOs untouched with zero per-frame vertex re-uploads.
    pub fn primitive_delta_from_node_matrices(&self, prim_idx: usize, node_worlds: &[Mat4]) -> Mat4 {
        let Some(prim) = self.primitives.get(prim_idx) else {
            return Mat4::IDENTITY;
        };
        let Some(ni) = prim.node_index else {
            return Mat4::IDENTITY;
        };
        let Some(&anim_world) = node_worlds.get(ni) else {
            return Mat4::IDENTITY;
        };
        anim_world.mul(prim.rest_world_inv)
    }

    /// Compute the delta transform matrix `animated_world * inv(rest_world)` for primitive `prim_idx`
    /// at time `t_sec` in animation clip `clip_idx`, so GPU callers can simply multiply
    /// `m_world.mul(delta)` while keeping static cached VBOs 100% untouched.
    pub fn eval_primitive_delta_matrix(
        &self,
        prim_idx: usize,
        clip_idx: usize,
        t_sec: f32,
        loop_anim: bool,
    ) -> Mat4 {
        let Some(prim) = self.primitives.get(prim_idx) else {
            return Mat4::IDENTITY;
        };
        if prim.node_index.is_none() || clip_idx >= self.animations.len() {
            return Mat4::IDENTITY;
        }
        let worlds = self.eval_animated_node_matrices(clip_idx, t_sec, loop_anim);
        self.primitive_delta_from_node_matrices(prim_idx, &worlds)
    }
}

fn parse_glb_node_trs(node: &serde_json::Value) -> ([f32; 3], [f32; 4], [f32; 3], Option<Mat4>) {
    let raw_matrix = node
        .get("matrix")
        .and_then(|v| v.as_array())
        .filter(|a| a.len() == 16)
        .map(|arr| {
            let mut m = [[0.0_f32; 4]; 4];
            for c in 0..4 {
                for r in 0..4 {
                    m[c][r] = arr[c * 4 + r].as_f64().unwrap_or(0.0) as f32;
                }
            }
            Mat4(m)
        });
    let t = node
        .get("translation")
        .and_then(|v| v.as_array())
        .filter(|a| a.len() == 3)
        .map(|a| {
            [
                a[0].as_f64().unwrap_or(0.0) as f32,
                a[1].as_f64().unwrap_or(0.0) as f32,
                a[2].as_f64().unwrap_or(0.0) as f32,
            ]
        })
        .unwrap_or_else(|| {
            raw_matrix
                .map(|m| [m.0[3][0], m.0[3][1], m.0[3][2]])
                .unwrap_or([0.0, 0.0, 0.0])
        });
    let r = node
        .get("rotation")
        .and_then(|v| v.as_array())
        .filter(|a| a.len() == 4)
        .map(|a| {
            quat_normalize([
                a[0].as_f64().unwrap_or(0.0) as f32,
                a[1].as_f64().unwrap_or(0.0) as f32,
                a[2].as_f64().unwrap_or(0.0) as f32,
                a[3].as_f64().unwrap_or(1.0) as f32,
            ])
        })
        .unwrap_or([0.0, 0.0, 0.0, 1.0]);
    let s = node
        .get("scale")
        .and_then(|v| v.as_array())
        .filter(|a| a.len() == 3)
        .map(|a| {
            [
                a[0].as_f64().unwrap_or(1.0) as f32,
                a[1].as_f64().unwrap_or(1.0) as f32,
                a[2].as_f64().unwrap_or(1.0) as f32,
            ]
        })
        .unwrap_or([1.0, 1.0, 1.0]);
    (t, r, s, raw_matrix)
}

/// Parse a binary glTF 2.0 (`.glb`) file into a full multi-primitive PBR [`GlbScene`]
/// including node-hierarchy transforms, materials, and embedded textures.
pub fn parse_glb_scene(bytes: &[u8]) -> Result<GlbScene> {
    if bytes.len() < 20 || &bytes[0..4] != b"glTF" {
        bail!("Invalid GLB header (expected `glTF` magic)");
    }
    let version = u32::from_le_bytes(bytes[4..8].try_into().unwrap());
    if version != 2 {
        bail!("Unsupported GLB version {version} (expected glTF 2.0)");
    }

    let mut offset = 12usize;
    let mut json_chunk: Option<&[u8]> = None;
    let mut bin_chunk: Option<&[u8]> = None;

    while offset + 8 <= bytes.len() {
        let chunk_len = u32::from_le_bytes(bytes[offset..offset + 4].try_into().unwrap()) as usize;
        let chunk_type = u32::from_le_bytes(bytes[offset + 4..offset + 8].try_into().unwrap());
        let start = offset + 8;
        let end = start
            .checked_add(chunk_len)
            .context("GLB chunk length overflow")?;
        if end > bytes.len() {
            bail!("GLB chunk truncated: need {end} bytes, file has {}", bytes.len());
        }
        match chunk_type {
            0x4E4F_534A => json_chunk = Some(&bytes[start..end]), // JSON
            0x004E_4942 => bin_chunk = Some(&bytes[start..end]),  // BIN
            _ => {}
        }
        offset = end;
    }

    let json_bytes = json_chunk.context("GLB missing JSON chunk")?;
    let bin = bin_chunk.context("GLB missing BIN chunk")?;
    let doc: serde_json::Value =
        serde_json::from_slice(json_bytes).context("Failed parsing GLB JSON chunk")?;

    let accessors = doc
        .get("accessors")
        .and_then(|v| v.as_array())
        .context("GLB missing accessors array")?;
    let buffer_views = doc
        .get("bufferViews")
        .and_then(|v| v.as_array())
        .context("GLB missing bufferViews array")?;
    let meshes = doc
        .get("meshes")
        .and_then(|v| v.as_array())
        .context("GLB missing meshes array")?;
    let materials = doc.get("materials").and_then(|v| v.as_array());
    let textures = doc.get("textures").and_then(|v| v.as_array());
    let images_json = doc.get("images").and_then(|v| v.as_array());

    // Extract embedded binary images (`images[].bufferView`)
    let mut embedded_images: Vec<Vec<u8>> = Vec::new();
    if let Some(imgs) = images_json {
        for img in imgs {
            if let Some(bv_idx) = img.get("bufferView").and_then(|v| v.as_u64())
                && let Some(bv) = buffer_views.get(bv_idx as usize)
            {
                let bv_off = bv.get("byteOffset").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                let bv_len = bv.get("byteLength").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
                if let Some(end) = bv_off.checked_add(bv_len)
                    && end <= bin.len()
                {
                    embedded_images.push(bin[bv_off..end].to_vec());
                    continue;
                }
            }
            embedded_images.push(Vec::new());
        }
    }

    let resolve_tex_img = |tex_info: Option<&serde_json::Value>| -> Option<usize> {
        let tex_idx = tex_info?.get("index")?.as_u64()? as usize;
        let tex = textures?.get(tex_idx)?;
        let src_idx = tex.get("source")?.as_u64()? as usize;
        if embedded_images.get(src_idx).is_some_and(|b| !b.is_empty()) {
            Some(src_idx)
        } else {
            None
        }
    };

    // Parse glTF 2.0 node hierarchy (`nodes[]`) and compute rest-pose world matrices.
    let mut glb_nodes: Vec<GlbNode> = Vec::new();
    let mut mesh_instances: Vec<(Option<usize>, usize, Mat4)> = Vec::new();
    if let Some(nodes_json) = doc.get("nodes").and_then(|v| v.as_array()) {
        let node_count = nodes_json.len();
        glb_nodes.reserve(node_count);
        for node in nodes_json {
            let (translation, rotation, scale, raw_matrix) = parse_glb_node_trs(node);
            let name = node.get("name").and_then(|v| v.as_str()).map(String::from);
            let mesh = node.get("mesh").and_then(|v| v.as_u64()).map(|m| m as usize);
            let children = node
                .get("children")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|c| c.as_u64().map(|ci| ci as usize))
                        .filter(|&ci| ci < node_count)
                        .collect::<Vec<_>>()
                })
                .unwrap_or_default();
            glb_nodes.push(GlbNode {
                name,
                parent: None,
                children,
                mesh,
                translation,
                rotation,
                scale,
                raw_matrix,
                rest_world: Mat4::IDENTITY,
            });
        }
        for ni in 0..node_count {
            let kids = glb_nodes[ni].children.clone();
            for ci in kids {
                if ci < node_count && ci != ni {
                    glb_nodes[ci].parent = Some(ni);
                }
            }
        }
        let rest_locals: Vec<Mat4> = glb_nodes.iter().map(|n| n.local_rest_matrix()).collect();
        let mut memo: Vec<Option<Mat4>> = vec![None; node_count];
        for ni in 0..node_count {
            resolve_node_world(ni, &glb_nodes, &rest_locals, &mut memo, 0);
        }
        for (ni, m) in memo.into_iter().enumerate() {
            glb_nodes[ni].rest_world = m.unwrap_or(Mat4::IDENTITY);
        }

        fn walk_node(
            node_idx: usize,
            nodes: &[GlbNode],
            out: &mut Vec<(Option<usize>, usize, Mat4)>,
            depth: usize,
        ) {
            if depth > 64 {
                return;
            }
            let Some(node) = nodes.get(node_idx) else {
                return;
            };
            if let Some(mi) = node.mesh {
                out.push((Some(node_idx), mi, node.rest_world));
            }
            for &ci in &node.children {
                walk_node(ci, nodes, out, depth + 1);
            }
        }

        let scene_idx = doc.get("scene").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
        if let Some(root_nodes) = doc
            .get("scenes")
            .and_then(|v| v.as_array())
            .and_then(|s| s.get(scene_idx))
            .and_then(|s| s.get("nodes"))
            .and_then(|v| v.as_array())
        {
            for rn in root_nodes {
                if let Some(ni) = rn.as_u64() {
                    walk_node(ni as usize, &glb_nodes, &mut mesh_instances, 0);
                }
            }
        }
        if mesh_instances.is_empty() {
            for (ni, nd) in glb_nodes.iter().enumerate() {
                if let Some(mi) = nd.mesh {
                    mesh_instances.push((Some(ni), mi, nd.rest_world));
                }
            }
        }
    }
    if mesh_instances.is_empty() {
        for mi in 0..meshes.len() {
            mesh_instances.push((None, mi, Mat4::IDENTITY));
        }
    }

    let read_accessor_slice = |acc_idx: usize| -> Result<(&[u8], usize, usize, u64)> {
        let acc = accessors
            .get(acc_idx)
            .with_context(|| format!("GLB accessor index {acc_idx} out of range"))?;
        let bv_idx = acc
            .get("bufferView")
            .and_then(|v| v.as_u64())
            .context("GLB accessor missing bufferView")? as usize;
        let bv = buffer_views
            .get(bv_idx)
            .with_context(|| format!("GLB bufferView index {bv_idx} out of range"))?;
        let bv_offset = bv.get("byteOffset").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
        let bv_len = bv.get("byteLength").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
        let acc_offset = acc.get("byteOffset").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
        let count = acc
            .get("count")
            .and_then(|v| v.as_u64())
            .context("GLB accessor missing count")? as usize;
        let comp_type = acc
            .get("componentType")
            .and_then(|v| v.as_u64())
            .context("GLB accessor missing componentType")?;
        let stride = bv.get("byteStride").and_then(|v| v.as_u64()).unwrap_or(0) as usize;
        let bv_end = if bv_len > 0 {
            bv_offset.checked_add(bv_len).context("GLB bufferView overflow")?
        } else {
            bin.len()
        };
        if bv_end > bin.len() {
            bail!("GLB bufferView out of BIN bounds");
        }
        let start = bv_offset.checked_add(acc_offset).context("GLB accessor offset overflow")?;
        if start > bv_end {
            bail!("GLB accessor offset out of bufferView bounds");
        }
        Ok((&bin[start..bv_end], count, stride, comp_type))
    };

    let mut primitives = Vec::new();
    let mut bmin = [f32::INFINITY; 3];
    let mut bmax = [f32::NEG_INFINITY; 3];

    for (node_index, mesh_idx, world_m) in mesh_instances {
        let rest_world_inv = world_m.inverse().unwrap_or(Mat4::IDENTITY);
        let Some(mesh) = meshes.get(mesh_idx) else {
            continue;
        };
        let Some(prims) = mesh.get("primitives").and_then(|v| v.as_array()) else {
            continue;
        };
        for prim in prims {
            let mode = prim.get("mode").and_then(|v| v.as_u64()).unwrap_or(4);
            if mode != 4 {
                continue;
            }
            let Some(attrs) = prim.get("attributes").and_then(|v| v.as_object()) else {
                continue;
            };
            let Some(pos_idx) = attrs.get("POSITION").and_then(|v| v.as_u64()) else {
                continue;
            };
            let (pos_raw, v_count, pos_stride_raw, pos_ct) =
                read_accessor_slice(pos_idx as usize)?;
            if pos_ct != 5126 {
                bail!("GLB POSITION must be FLOAT (5126), got {pos_ct}");
            }
            let pos_stride = pos_stride_raw.max(12);
            if v_count > 0
                && v_count
                    .saturating_sub(1)
                    .saturating_mul(pos_stride)
                    .saturating_add(12)
                    > pos_raw.len()
            {
                bail!("GLB POSITION buffer truncated for {v_count} vertices");
            }

            let norm_data = attrs
                .get("NORMAL")
                .and_then(|v| v.as_u64())
                .and_then(|i| read_accessor_slice(i as usize).ok());
            let uv_data = attrs
                .get("TEXCOORD_0")
                .and_then(|v| v.as_u64())
                .and_then(|i| read_accessor_slice(i as usize).ok());

            let mut verts = Vec::with_capacity(v_count);
            for vi in 0..v_count {
                let po = vi * pos_stride;
                if po + 12 > pos_raw.len() {
                    bail!("GLB POSITION truncated at vertex {vi}");
                }
                let local_pos = [
                    f32::from_le_bytes(pos_raw[po..po + 4].try_into().unwrap()),
                    f32::from_le_bytes(pos_raw[po + 4..po + 8].try_into().unwrap()),
                    f32::from_le_bytes(pos_raw[po + 8..po + 12].try_into().unwrap()),
                ];
                let pos = world_m.transform_point(local_pos);
                for k in 0..3 {
                    if pos[k] < bmin[k] {
                        bmin[k] = pos[k];
                    }
                    if pos[k] > bmax[k] {
                        bmax[k] = pos[k];
                    }
                }
                let local_normal = if let Some((nr, nc, nst, 5126)) = norm_data {
                    let ns = if nst > 0 { nst } else { 12 };
                    let no = vi * ns;
                    if vi < nc && no + 12 <= nr.len() {
                        [
                            f32::from_le_bytes(nr[no..no + 4].try_into().unwrap()),
                            f32::from_le_bytes(nr[no + 4..no + 8].try_into().unwrap()),
                            f32::from_le_bytes(nr[no + 8..no + 12].try_into().unwrap()),
                        ]
                    } else {
                        [0.0, 0.0, 1.0]
                    }
                } else {
                    [0.0, 0.0, 1.0]
                };
                let normal = world_m.transform_normal(local_normal);
                let uv = if let Some((ur, uc, ust, 5126)) = uv_data {
                    let us = if ust > 0 { ust } else { 8 };
                    let uo = vi * us;
                    if vi < uc && uo + 8 <= ur.len() {
                        [
                            f32::from_le_bytes(ur[uo..uo + 4].try_into().unwrap()),
                            f32::from_le_bytes(ur[uo + 4..uo + 8].try_into().unwrap()),
                        ]
                    } else {
                        [0.0, 0.0]
                    }
                } else {
                    [0.0, 0.0]
                };
                verts.push(Vertex3D { pos, normal, uv });
            }

            let had_normals = norm_data.is_some();
            let mut indices = Vec::new();
            if let Some(ind_idx) = prim.get("indices").and_then(|v| v.as_u64()) {
                let (ir, ic, _, ict) = read_accessor_slice(ind_idx as usize)?;
                let elem_bytes = match ict {
                    5121 => 1usize,
                    5123 => 2usize,
                    5125 => 4usize,
                    other => bail!("Unsupported GLB index componentType {other}"),
                };
                if ic.saturating_mul(elem_bytes) > ir.len() {
                    bail!("GLB index buffer truncated for {ic} indices");
                }
                indices.reserve(ic);
                for k in 0..ic {
                    let idx_val = match ict {
                        5121 => ir[k] as u32,
                        5123 => u16::from_le_bytes(ir[k * 2..k * 2 + 2].try_into().unwrap()) as u32,
                        5125 => u32::from_le_bytes(ir[k * 4..k * 4 + 4].try_into().unwrap()),
                        _ => unreachable!(),
                    };
                    if (idx_val as usize) >= v_count {
                        bail!("GLB index {idx_val} out of bounds for primitive vertex count {v_count}");
                    }
                    indices.push(idx_val);
                }
            } else {
                indices.extend(0..v_count as u32);
            }

            if !had_normals {
                let mut acc = vec![[0.0_f32; 3]; v_count];
                for tri in indices.chunks_exact(3) {
                    let i0 = tri[0] as usize;
                    let i1 = tri[1] as usize;
                    let i2 = tri[2] as usize;
                    let p0 = Vec3(verts[i0].pos);
                    let p1 = Vec3(verts[i1].pos);
                    let p2 = Vec3(verts[i2].pos);
                    let fnrm = p1.sub(p0).cross(p2.sub(p0));
                    for idx in [i0, i1, i2] {
                        acc[idx][0] += fnrm.0[0];
                        acc[idx][1] += fnrm.0[1];
                        acc[idx][2] += fnrm.0[2];
                    }
                }
                for (vi, sum) in acc.into_iter().enumerate() {
                    verts[vi].normal = Vec3(sum).normalize().0;
                }
            }

            // Parse glTF PBR material factors & texture bindings
            let mut base_color_factor = [1.0_f32, 1.0, 1.0, 1.0];
            let mut metallic_factor = 1.0_f32;
            let mut roughness_factor = 1.0_f32;
            let mut emissive_factor = [0.0_f32; 3];
            let mut base_color_image_idx = None;
            let mut normal_image_idx = None;
            let mut mr_image_idx = None;
            let mut normal_scale = 1.0_f32;

            if let Some(mat_idx) = prim.get("material").and_then(|v| v.as_u64())
                && let Some(mat) = materials.and_then(|ms| ms.get(mat_idx as usize))
            {
                if let Some(pbr) = mat.get("pbrMetallicRoughness") {
                    if let Some(arr) = pbr.get("baseColorFactor").and_then(|v| v.as_array())
                        && arr.len() == 4
                    {
                        for k in 0..4 {
                            base_color_factor[k] = arr[k].as_f64().unwrap_or(1.0) as f32;
                        }
                    }
                    if let Some(mf) = pbr.get("metallicFactor").and_then(|v| v.as_f64()) {
                        metallic_factor = mf as f32;
                    }
                    if let Some(rf) = pbr.get("roughnessFactor").and_then(|v| v.as_f64()) {
                        roughness_factor = rf as f32;
                    }
                    base_color_image_idx = resolve_tex_img(pbr.get("baseColorTexture"));
                    mr_image_idx = resolve_tex_img(pbr.get("metallicRoughnessTexture"));
                }
                if let Some(nt) = mat.get("normalTexture") {
                    normal_image_idx = resolve_tex_img(Some(nt));
                    if let Some(sc) = nt.get("scale").and_then(|v| v.as_f64()) {
                        normal_scale = sc as f32;
                    }
                }
                if let Some(arr) = mat.get("emissiveFactor").and_then(|v| v.as_array())
                    && arr.len() == 3
                {
                    for k in 0..3 {
                        emissive_factor[k] = arr[k].as_f64().unwrap_or(0.0) as f32;
                    }
                }
            }

            primitives.push(GlbPrimitive {
                mesh: MeshData {
                    vertices: verts,
                    indices,
                },
                base_color_factor,
                metallic_factor,
                roughness_factor,
                emissive_factor,
                base_color_image_idx,
                normal_image_idx,
                mr_image_idx,
                normal_scale,
                node_index,
                rest_world: world_m,
                rest_world_inv,
            });
        }
    }

    if primitives.is_empty() {
        bail!("GLB contained no valid mesh geometry");
    }

    // Parse glTF 2.0 keyframe animations (`animations[]`)
    let mut animations: Vec<GlbAnimation> = Vec::new();
    if let Some(anims_json) = doc.get("animations").and_then(|v| v.as_array()) {
        let read_comp_f32 = |raw: &[u8], off: usize, comp_type: u64| -> Option<f32> {
            match comp_type {
                5126 => {
                    let b: [u8; 4] = raw.get(off..off + 4)?.try_into().ok()?;
                    Some(f32::from_le_bytes(b))
                }
                5120 => Some(((*raw.get(off)? as i8) as f32 / 127.0).max(-1.0)),
                5121 => Some((*raw.get(off)?) as f32 / 255.0),
                5122 => {
                    let b: [u8; 2] = raw.get(off..off + 2)?.try_into().ok()?;
                    Some((i16::from_le_bytes(b) as f32 / 32767.0).max(-1.0))
                }
                5123 => {
                    let b: [u8; 2] = raw.get(off..off + 2)?.try_into().ok()?;
                    Some(u16::from_le_bytes(b) as f32 / 65535.0)
                }
                _ => None,
            }
        };
        let comp_bytes = |comp_type: u64| -> Option<usize> {
            match comp_type {
                5120 | 5121 => Some(1),
                5122 | 5123 => Some(2),
                5126 => Some(4),
                _ => None,
            }
        };

        for anim in anims_json {
            let name = anim.get("name").and_then(|v| v.as_str()).map(String::from);
            let samplers = anim.get("samplers").and_then(|v| v.as_array());
            let channels_json = anim.get("channels").and_then(|v| v.as_array());
            let mut channels = Vec::new();
            let mut duration_sec = 0.0_f32;

            if let (Some(samplers), Some(channels_json)) = (samplers, channels_json) {
                for ch in channels_json {
                    let Some(sampler_idx) = ch.get("sampler").and_then(|v| v.as_u64()) else {
                        continue;
                    };
                    let Some(sampler) = samplers.get(sampler_idx as usize) else {
                        continue;
                    };
                    let Some(target) = ch.get("target") else {
                        continue;
                    };
                    let Some(target_node) = target.get("node").and_then(|v| v.as_u64()) else {
                        continue;
                    };
                    let target_node = target_node as usize;
                    if target_node >= glb_nodes.len() {
                        continue;
                    }
                    let path = match target.get("path").and_then(|v| v.as_str()) {
                        Some("translation") => GlbAnimPath::Translation,
                        Some("rotation") => GlbAnimPath::Rotation,
                        Some("scale") => GlbAnimPath::Scale,
                        _ => continue,
                    };
                    let interpolation = match sampler.get("interpolation").and_then(|v| v.as_str()) {
                        Some("STEP") => GlbInterpolation::Step,
                        Some("CUBICSPLINE") => GlbInterpolation::CubicSpline,
                        _ => GlbInterpolation::Linear,
                    };
                    let Some(in_idx) = sampler.get("input").and_then(|v| v.as_u64()) else {
                        continue;
                    };
                    let Some(out_idx) = sampler.get("output").and_then(|v| v.as_u64()) else {
                        continue;
                    };
                    let Ok((in_raw, in_count, in_stride_raw, in_ct)) =
                        read_accessor_slice(in_idx as usize)
                    else {
                        continue;
                    };
                    if in_ct != 5126 || in_count == 0 {
                        continue;
                    }
                    let in_stride = in_stride_raw.max(4);
                    let mut times = Vec::with_capacity(in_count);
                    let mut ok_times = true;
                    for k in 0..in_count {
                        let off = k * in_stride;
                        if let Some(ts) = read_comp_f32(in_raw, off, 5126) {
                            times.push(ts);
                        } else {
                            ok_times = false;
                            break;
                        }
                    }
                    if !ok_times || times.is_empty() {
                        continue;
                    }

                    let Ok((out_raw, out_count, out_stride_raw, out_ct)) =
                        read_accessor_slice(out_idx as usize)
                    else {
                        continue;
                    };
                    let Some(cb) = comp_bytes(out_ct) else {
                        continue;
                    };
                    let min_needed = if interpolation == GlbInterpolation::CubicSpline {
                        in_count * 3
                    } else {
                        in_count
                    };
                    if out_count < min_needed {
                        continue;
                    }

                    let values = match path {
                        GlbAnimPath::Translation | GlbAnimPath::Scale => {
                            if out_ct != 5126 {
                                continue;
                            }
                            let stride = out_stride_raw.max(cb * 3);
                            let mut v = Vec::with_capacity(out_count);
                            let mut ok = true;
                            for k in 0..out_count {
                                let base = k * stride;
                                let (Some(x), Some(y), Some(z)) = (
                                    read_comp_f32(out_raw, base, out_ct),
                                    read_comp_f32(out_raw, base + cb, out_ct),
                                    read_comp_f32(out_raw, base + cb * 2, out_ct),
                                ) else {
                                    ok = false;
                                    break;
                                };
                                v.push([x, y, z]);
                            }
                            if !ok {
                                continue;
                            }
                            GlbAnimOutput::Vec3(v)
                        }
                        GlbAnimPath::Rotation => {
                            let stride = out_stride_raw.max(cb * 4);
                            let mut q = Vec::with_capacity(out_count);
                            let mut ok = true;
                            for k in 0..out_count {
                                let base = k * stride;
                                let (Some(x), Some(y), Some(z), Some(w)) = (
                                    read_comp_f32(out_raw, base, out_ct),
                                    read_comp_f32(out_raw, base + cb, out_ct),
                                    read_comp_f32(out_raw, base + cb * 2, out_ct),
                                    read_comp_f32(out_raw, base + cb * 3, out_ct),
                                ) else {
                                    ok = false;
                                    break;
                                };
                                q.push([x, y, z, w]);
                            }
                            if !ok {
                                continue;
                            }
                            GlbAnimOutput::Quat(q)
                        }
                    };

                    if let Some(&last_t) = times.last()
                        && last_t > duration_sec
                    {
                        duration_sec = last_t;
                    }
                    channels.push(GlbAnimChannel {
                        target_node,
                        path,
                        interpolation,
                        times,
                        values,
                    });
                }
            }

            animations.push(GlbAnimation {
                name,
                duration_sec,
                channels,
            });
        }
    }

    Ok(GlbScene {
        primitives,
        images: embedded_images,
        bounds_min: bmin,
        bounds_max: bmax,
        nodes: glb_nodes,
        animations,
    })
}

/// Parse a binary glTF 2.0 (`.glb`) file into merged `MeshData` (`POSITION`, `NORMAL`, `TEXCOORD_0`, `indices`).
pub fn parse_glb_mesh(bytes: &[u8]) -> Result<MeshData> {
    let scene = parse_glb_scene(bytes)?;
    let mut all_verts = Vec::new();
    let mut all_indices = Vec::new();
    for prim in scene.primitives {
        let base = all_verts.len() as u32;
        all_verts.extend(prim.mesh.vertices);
        all_indices.extend(prim.mesh.indices.into_iter().map(|i| i + base));
    }
    Ok(MeshData {
        vertices: all_verts,
        indices: all_indices,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::{FRAC_PI_2, FRAC_PI_4};

    fn approx_eq(a: f32, b: f32, eps: f32) -> bool {
        (a - b).abs() <= eps
    }

    fn approx_vec3(a: [f32; 3], b: [f32; 3], eps: f32) -> bool {
        approx_eq(a[0], b[0], eps) && approx_eq(a[1], b[1], eps) && approx_eq(a[2], b[2], eps)
    }

    fn pack_glb(json_str: &str, bin_in: &[u8]) -> Vec<u8> {
        let mut json_bytes = json_str.as_bytes().to_vec();
        while json_bytes.len() % 4 != 0 {
            json_bytes.push(b' ');
        }
        let mut bin = bin_in.to_vec();
        while bin.len() % 4 != 0 {
            bin.push(0);
        }
        let total_len = (12 + 8 + json_bytes.len() + 8 + bin.len()) as u32;
        let mut glb = Vec::with_capacity(total_len as usize);
        glb.extend_from_slice(b"glTF");
        glb.extend_from_slice(&2u32.to_le_bytes());
        glb.extend_from_slice(&total_len.to_le_bytes());
        glb.extend_from_slice(&(json_bytes.len() as u32).to_le_bytes());
        glb.extend_from_slice(&0x4E4F_534Au32.to_le_bytes());
        glb.extend_from_slice(&json_bytes);
        glb.extend_from_slice(&(bin.len() as u32).to_le_bytes());
        glb.extend_from_slice(&0x004E_4942u32.to_le_bytes());
        glb.extend_from_slice(&bin);
        glb
    }

    #[test]
    fn mat4_inverse_roundtrip_on_trs_composition() {
        let parent = Mat4::trs([1.5, -2.25, 3.0], [25.0, -40.0, 15.0], [1.2, 0.8, 1.5]);
        let child = Mat4::trs([-0.75, 1.1, 0.5], [-10.0, 65.0, 5.0], [0.5, 2.0, 0.75]);
        let m = parent.mul(child);
        let inv = m.inverse().expect("non-singular TRS matrix must invert");
        let id = m.mul(inv);
        for c in 0..4 {
            for r in 0..4 {
                let expected = if c == r { 1.0 } else { 0.0 };
                assert!(
                    approx_eq(id.0[c][r], expected, 1e-5),
                    "id[{c}][{r}] = {}, expected {expected}",
                    id.0[c][r]
                );
            }
        }
    }

    #[test]
    fn glb_node_keyframe_animation_evaluates_translation_slerp_hierarchy_and_loop() {
        // Build a spec-compliant binary .glb with:
        //   node 0 (parent): rest translation [1, 0, 0], animated translation [1, 0, 0] -> [3, 0, 0] over [0.0, 2.0]s
        //   node 1 (child of 0, has triangle mesh): rest translation [0, 1, 0],
        //     animated rotation around +Z from 0 deg -> 90 deg over [0.0, 2.0]s (LINEAR SLERP)
        // Triangle vertex 1 is local [1, 0, 0] -> rest world [1 + 0 + 1, 0 + 1 + 0, 0] = [2, 1, 0].
        let mut bin = Vec::new();
        // bv 0: 3 vertex positions (36 bytes)
        let positions: [[f32; 3]; 3] = [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]];
        for p in positions {
            for v in p {
                bin.extend_from_slice(&v.to_le_bytes());
            }
        }
        // bv 1: 3 u16 indices (6 bytes) + 2 bytes pad -> offset 36, len 6
        let indices: [u16; 3] = [0, 1, 2];
        for idx in indices {
            bin.extend_from_slice(&idx.to_le_bytes());
        }
        bin.extend_from_slice(&[0u8; 2]); // align to 44

        // bv 2: keyframe times [0.0, 2.0] (8 bytes) at offset 44
        let times_off = bin.len();
        for t in [0.0_f32, 2.0_f32] {
            bin.extend_from_slice(&t.to_le_bytes());
        }
        // bv 3: parent translation keyframes [1,0,0] -> [3,0,0] (24 bytes) at offset 52
        let trans_off = bin.len();
        for tr in [[1.0_f32, 0.0, 0.0], [3.0, 0.0, 0.0]] {
            for v in tr {
                bin.extend_from_slice(&v.to_le_bytes());
            }
        }
        // bv 4: child rotation quaternion keyframes: 0 deg -> +90 deg about +Z (32 bytes) at offset 76
        let rot_off = bin.len();
        let q0 = [0.0_f32, 0.0, 0.0, 1.0];
        let q1 = [0.0_f32, 0.0, FRAC_PI_4.sin(), FRAC_PI_4.cos()]; // 90 deg = 2 * 45 deg
        for q in [q0, q1] {
            for v in q {
                bin.extend_from_slice(&v.to_le_bytes());
            }
        }

        let json = format!(
            r#"{{
                "asset": {{"version": "2.0"}},
                "scene": 0,
                "scenes": [{{"nodes": [0]}}],
                "nodes": [
                    {{"name": "parent_arm", "translation": [1.0, 0.0, 0.0], "children": [1]}},
                    {{"name": "child_blade", "translation": [0.0, 1.0, 0.0], "mesh": 0}}
                ],
                "buffers": [{{"byteLength": {}}}],
                "bufferViews": [
                    {{"buffer": 0, "byteOffset": 0, "byteLength": 36}},
                    {{"buffer": 0, "byteOffset": 36, "byteLength": 6}},
                    {{"buffer": 0, "byteOffset": {}, "byteLength": 8}},
                    {{"buffer": 0, "byteOffset": {}, "byteLength": 24}},
                    {{"buffer": 0, "byteOffset": {}, "byteLength": 32}}
                ],
                "accessors": [
                    {{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"}},
                    {{"bufferView": 1, "componentType": 5123, "count": 3, "type": "SCALAR"}},
                    {{"bufferView": 2, "componentType": 5126, "count": 2, "type": "SCALAR"}},
                    {{"bufferView": 3, "componentType": 5126, "count": 2, "type": "VEC3"}},
                    {{"bufferView": 4, "componentType": 5126, "count": 2, "type": "VEC4"}}
                ],
                "meshes": [{{"primitives": [{{"attributes": {{"POSITION": 0}}, "indices": 1}}]}}],
                "animations": [{{
                    "name": "arm_sweep",
                    "samplers": [
                        {{"input": 2, "output": 3, "interpolation": "LINEAR"}},
                        {{"input": 2, "output": 4, "interpolation": "LINEAR"}}
                    ],
                    "channels": [
                        {{"sampler": 0, "target": {{"node": 0, "path": "translation"}}}},
                        {{"sampler": 1, "target": {{"node": 1, "path": "rotation"}}}}
                    ]
                }}]
            }}"#,
            bin.len(),
            times_off,
            trans_off,
            rot_off
        );

        let glb = pack_glb(&json, &bin);
        let scene = parse_glb_scene(&glb).expect("parse animated GLB");
        assert_eq!(scene.nodes.len(), 2);
        assert_eq!(scene.nodes[1].parent, Some(0));
        assert_eq!(scene.primitives.len(), 1);
        assert_eq!(scene.primitives[0].node_index, Some(1));
        assert_eq!(scene.animations.len(), 1);
        assert!(approx_eq(scene.animation_duration(0), 2.0, 1e-6));

        // Baked rest-pose vertex 1 should sit at [2.0, 1.0, 0.0]
        let v1_baked = scene.primitives[0].mesh.vertices[1].pos;
        assert!(approx_vec3(v1_baked, [2.0, 1.0, 0.0], 1e-5), "baked v1={v1_baked:?}");

        // t = 0.0 -> matches rest pose -> delta is identity, v1 stays [2.0, 1.0, 0.0]
        let d0 = scene.eval_primitive_delta_matrix(0, 0, 0.0, true);
        let p0 = d0.transform_point(v1_baked);
        assert!(approx_vec3(p0, [2.0, 1.0, 0.0], 1e-5), "t=0 p0={p0:?}");

        // t = 1.0 (midpoint) -> parent at [2, 0, 0], child at [0, 1, 0] rotated +45 deg around +Z.
        // Local [1, 0, 0] rotated +45 deg = [cos45, sin45, 0] -> world = [2 + cos45, 1 + sin45, 0].
        let d_mid = scene.eval_primitive_delta_matrix(0, 0, 1.0, true);
        let p_mid = d_mid.transform_point(v1_baked);
        let expected_mid = [2.0 + FRAC_PI_4.cos(), 1.0 + FRAC_PI_4.sin(), 0.0];
        assert!(
            approx_vec3(p_mid, expected_mid, 1e-4),
            "t=1.0 midpoint got {p_mid:?}, expected {expected_mid:?}"
        );

        // t = 3.0 with loop_anim=true wraps to 1.0 -> identical to midpoint!
        let d_loop = scene.eval_primitive_delta_matrix(0, 0, 3.0, true);
        let p_loop = d_loop.transform_point(v1_baked);
        assert!(
            approx_vec3(p_loop, expected_mid, 1e-4),
            "looped t=3.0 got {p_loop:?}, expected {expected_mid:?}"
        );

        // t = 3.0 with loop_anim=false clamps to end (t=2.0): parent=[3,0,0], rot=+90 deg ->
        // local [1,0,0] rotated +90 deg = [0, 1, 0] -> world = [3, 2, 0].
        let d_clamp = scene.eval_primitive_delta_matrix(0, 0, 3.0, false);
        let p_clamp = d_clamp.transform_point(v1_baked);
        let expected_end = [3.0 + FRAC_PI_2.cos(), 1.0 + FRAC_PI_2.sin(), 0.0];
        assert!(
            approx_vec3(p_clamp, expected_end, 1e-4),
            "clamped t=3.0 got {p_clamp:?}, expected {expected_end:?}"
        );

        // Verify serde backwards-compatibility & new animation defaults on CinemaObjectKind::GltfMesh
        let obj_min: CinemaObject = serde_json::from_value(serde_json::json!({
            "type": "gltf_mesh",
            "src": "asset://prop.glb"
        }))
        .expect("deserialize minimal GltfMesh");
        match obj_min.kind {
            CinemaObjectKind::GltfMesh {
                anim_clip,
                anim_speed,
                anim_loop,
                ..
            } => {
                assert_eq!(anim_clip, None);
                assert!(approx_eq(anim_speed, 1.0, 1e-6));
                assert!(anim_loop);
            }
            _ => panic!("expected GltfMesh"),
        }

        let obj_anim: CinemaObject = serde_json::from_value(serde_json::json!({
            "type": "gltf_mesh",
            "src": "asset://prop.glb",
            "anim_clip": 0,
            "anim_speed": 1.5,
            "anim_loop": false
        }))
        .expect("deserialize animated GltfMesh");
        match obj_anim.kind {
            CinemaObjectKind::GltfMesh {
                anim_clip,
                anim_speed,
                anim_loop,
                ..
            } => {
                assert_eq!(anim_clip, Some(0));
                assert!(approx_eq(anim_speed, 1.5, 1e-6));
                assert!(!anim_loop);
            }
            _ => panic!("expected GltfMesh"),
        }

        // Verify eval_animated_node_matrices matches primitive_delta_from_node_matrices directly
        let node_worlds = scene.eval_animated_node_matrices(0, 1.0, true);
        assert_eq!(node_worlds.len(), 2);
        let d_via_worlds = scene.primitive_delta_from_node_matrices(0, &node_worlds);
        let p_via_worlds = d_via_worlds.transform_point(v1_baked);
        assert!(approx_vec3(p_via_worlds, expected_mid, 1e-4));
    }

    #[test]
    fn glb_step_scale_and_shortest_path_slerp_work() {
        // Shortest-path SLERP across opposite hemisphere (-q represents same rotation as +q)
        let q_id = [0.0_f32, 0.0, 0.0, 1.0];
        let q_90_neg = [0.0_f32, 0.0, -FRAC_PI_4.sin(), -FRAC_PI_4.cos()]; // negated +90 deg
        let q_mid = quat_slerp(q_id, q_90_neg, 0.5);
        let m_mid = Mat4::from_quat(q_mid);
        let rot_pt = m_mid.transform_point([1.0, 0.0, 0.0]);
        assert!(
            approx_vec3(rot_pt, [FRAC_PI_4.cos(), FRAC_PI_4.sin(), 0.0], 1e-5),
            "shortest-path SLERP got {rot_pt:?}"
        );

        // STEP scale channel: [1,1,1] at t=0.0, [2,3,4] at t=1.0
        let mut bin = Vec::new();
        for p in [[0.0_f32, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]] {
            for v in p {
                bin.extend_from_slice(&v.to_le_bytes());
            }
        }
        let times_off = bin.len(); // 36
        for t in [0.0_f32, 1.0_f32] {
            bin.extend_from_slice(&t.to_le_bytes());
        }
        let scale_off = bin.len(); // 44
        for sc in [[1.0_f32, 1.0, 1.0], [2.0, 3.0, 4.0]] {
            for v in sc {
                bin.extend_from_slice(&v.to_le_bytes());
            }
        }
        let json = format!(
            r#"{{
                "asset": {{"version": "2.0"}},
                "nodes": [{{"mesh": 0}}],
                "buffers": [{{"byteLength": {}}}],
                "bufferViews": [
                    {{"buffer": 0, "byteOffset": 0, "byteLength": 36}},
                    {{"buffer": 0, "byteOffset": {}, "byteLength": 8}},
                    {{"buffer": 0, "byteOffset": {}, "byteLength": 24}}
                ],
                "accessors": [
                    {{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"}},
                    {{"bufferView": 1, "componentType": 5126, "count": 2, "type": "SCALAR"}},
                    {{"bufferView": 2, "componentType": 5126, "count": 2, "type": "VEC3"}}
                ],
                "meshes": [{{"primitives": [{{"attributes": {{"POSITION": 0}}}}]}}],
                "animations": [{{
                    "samplers": [{{"input": 1, "output": 2, "interpolation": "STEP"}}],
                    "channels": [{{"sampler": 0, "target": {{"node": 0, "path": "scale"}}}}]
                }}]
            }}"#,
            bin.len(),
            times_off,
            scale_off
        );
        let scene = parse_glb_scene(&pack_glb(&json, &bin)).expect("parse STEP scale GLB");
        // At t=0.9 (before t=1.0), STEP holds keyframe 0 -> scale [1,1,1]
        let d_hold = scene.eval_primitive_delta_matrix(0, 0, 0.9, false);
        assert!(approx_vec3(d_hold.transform_point([1.0, 1.0, 1.0]), [1.0, 1.0, 1.0], 1e-5));
        // At t=1.0 (clamped), STEP jumps to keyframe 1 -> scale [2,3,4]
        let d_jump = scene.eval_primitive_delta_matrix(0, 0, 1.0, false);
        assert!(approx_vec3(d_jump.transform_point([1.0, 1.0, 1.0]), [2.0, 3.0, 4.0], 1e-5));
    }
}
