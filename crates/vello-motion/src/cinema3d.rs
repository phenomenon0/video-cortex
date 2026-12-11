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
    /// Optional Cinema Grade, Vizvim Film Stock, AgX/OpenDRT, `.cube` 3D LUT, VHS, & Editorial config.
    #[serde(default)]
    pub grade: Option<crate::grade::CinemaGradeConfig>,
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
    /// Binary glTF 2.0 (`.glb`) 3D mesh loaded from `asset://` or disk.
    GltfMesh {
        src: String,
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

    pub fn transform_point(self, p: [f32; 3]) -> [f32; 3] {
        [
            self.0[0][0] * p[0] + self.0[1][0] * p[1] + self.0[2][0] * p[2] + self.0[3][0],
            self.0[0][1] * p[0] + self.0[1][1] * p[1] + self.0[2][1] * p[2] + self.0[3][1],
            self.0[0][2] * p[0] + self.0[1][2] * p[1] + self.0[2][2] * p[2] + self.0[3][2],
        ]
    }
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
/// (facing +Z, centered at origin) with a real hollow center bore and optional radial spoke slots.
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
    let mid_r_lo = r_in + (r_out - r_in) * 0.22;
    let mid_r_hi = r_in + (r_out - r_in) * 0.68;

    let mut vertices = Vec::new();
    let mut indices = Vec::new();

    let push_quad = |verts: &mut Vec<Vertex3D>,
                     idxs: &mut Vec<u32>,
                     p0: [f32; 3],
                     p1: [f32; 3],
                     p2: [f32; 3],
                     p3: [f32; 3],
                     n: [f32; 3]| {
        let base = verts.len() as u32;
        verts.push(Vertex3D { pos: p0, normal: n, uv: [0.0, 0.0] });
        verts.push(Vertex3D { pos: p1, normal: n, uv: [1.0, 0.0] });
        verts.push(Vertex3D { pos: p2, normal: n, uv: [1.0, 1.0] });
        verts.push(Vertex3D { pos: p3, normal: n, uv: [0.0, 1.0] });
        idxs.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    };

    let push_ring_sector = |verts: &mut Vec<Vertex3D>,
                            idxs: &mut Vec<u32>,
                            r0: f32,
                            r1: f32,
                            a0: f32,
                            a1: f32| {
        let (s0, c0) = a0.sin_cos();
        let (s1, c1) = a1.sin_cos();
        // Front (+Z)
        push_quad(
            verts,
            idxs,
            [r0 * c0, r0 * s0, hz],
            [r1 * c0, r1 * s0, hz],
            [r1 * c1, r1 * s1, hz],
            [r0 * c1, r0 * s1, hz],
            [0.0, 0.0, 1.0],
        );
        // Back (-Z)
        push_quad(
            verts,
            idxs,
            [r0 * c1, r0 * s1, -hz],
            [r1 * c1, r1 * s1, -hz],
            [r1 * c0, r1 * s0, -hz],
            [r0 * c0, r0 * s0, -hz],
            [0.0, 0.0, -1.0],
        );
        // Outer wall
        let am = 0.5 * (a0 + a1);
        let (sm, cm) = am.sin_cos();
        push_quad(
            verts,
            idxs,
            [r1 * c0, r1 * s0, -hz],
            [r1 * c0, r1 * s0, hz],
            [r1 * c1, r1 * s1, hz],
            [r1 * c1, r1 * s1, -hz],
            [cm, sm, 0.0],
        );
        // Inner wall
        push_quad(
            verts,
            idxs,
            [r0 * c1, r0 * s1, -hz],
            [r0 * c1, r0 * s1, hz],
            [r0 * c0, r0 * s0, hz],
            [r0 * c0, r0 * s0, -hz],
            [-cm, -sm, 0.0],
        );
    };

    for i in 0..segs {
        let a0 = (i as f32 / segs as f32) * TAU;
        let a1 = ((i + 1) as f32 / segs as f32) * TAU;
        if slots == 0 {
            push_ring_sector(&mut vertices, &mut indices, r_in, r_out, a0, a1);
        } else {
            // Solid inner hub + solid outer friction ring + slotted middle spoke ring
            push_ring_sector(&mut vertices, &mut indices, r_in, mid_r_lo, a0, a1);
            push_ring_sector(&mut vertices, &mut indices, mid_r_hi, r_out, a0, a1);
            let slot_phase = (((i as f32 + 0.5) / segs as f32) * (slots as f32)).fract();
            if slot_phase < 0.42 {
                push_ring_sector(&mut vertices, &mut indices, mid_r_lo, mid_r_hi, a0, a1);
            }
        }
    }

    MeshData { vertices, indices }
}

/// Build a 3D toothed gear lying in the XY plane.
pub fn build_gear_mesh(outer_radius: f32, inner_radius: f32, thickness: f32, teeth: u32) -> MeshData {
    let t = teeth.clamp(6, 48);
    let segs = t * 4;
    let r_root = outer_radius * 0.84;
    let r_tip = outer_radius;
    let r_in = inner_radius.clamp(0.05, r_root * 0.85);
    let hz = thickness.max(0.02) * 0.5;
    let mut vertices = Vec::new();
    let mut indices = Vec::new();

    let push_quad = |verts: &mut Vec<Vertex3D>,
                     idxs: &mut Vec<u32>,
                     p0: [f32; 3],
                     p1: [f32; 3],
                     p2: [f32; 3],
                     p3: [f32; 3],
                     n: [f32; 3]| {
        let base = verts.len() as u32;
        verts.push(Vertex3D { pos: p0, normal: n, uv: [0.0, 0.0] });
        verts.push(Vertex3D { pos: p1, normal: n, uv: [1.0, 0.0] });
        verts.push(Vertex3D { pos: p2, normal: n, uv: [1.0, 1.0] });
        verts.push(Vertex3D { pos: p3, normal: n, uv: [0.0, 1.0] });
        idxs.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3]);
    };

    for i in 0..segs {
        let a0 = (i as f32 / segs as f32) * TAU;
        let a1 = ((i + 1) as f32 / segs as f32) * TAU;
        let r_o = if (i % 4) < 2 { r_tip } else { r_root };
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
        );
        push_quad(
            &mut vertices,
            &mut indices,
            [r_in * c1, r_in * s1, -hz],
            [r_o * c1, r_o * s1, -hz],
            [r_o * c0, r_o * s0, -hz],
            [r_in * c0, r_in * s0, -hz],
            [0.0, 0.0, -1.0],
        );
        push_quad(
            &mut vertices,
            &mut indices,
            [r_o * c0, r_o * s0, -hz],
            [r_o * c0, r_o * s0, hz],
            [r_o * c1, r_o * s1, hz],
            [r_o * c1, r_o * s1, -hz],
            [cm, sm, 0.0],
        );
        push_quad(
            &mut vertices,
            &mut indices,
            [r_in * c1, r_in * s1, -hz],
            [r_in * c1, r_in * s1, hz],
            [r_in * c0, r_in * s0, hz],
            [r_in * c0, r_in * s0, -hz],
            [-cm, -sm, 0.0],
        );
    }

    MeshData { vertices, indices }
}

/// Build an animated radial burst of glowing 3D spark streaks at time `t_sec`.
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

        let life = (t_sec * speed.max(0.1) + h0).fract();
        let angle = h1 * TAU + t_sec * 1.4;
        let tilt = (h2 - 0.5) * 0.7;
        let dist = radius * (0.78 + life * 1.15);
        let dir = Vec3::new(angle.cos(), angle.sin(), tilt).normalize();
        let perp = Vec3::new(-angle.sin(), angle.cos(), 0.0).normalize();

        let p0 = dir.scale(dist);
        let len = streak_length * (1.0 - life * 0.55);
        let p1 = p0.add(dir.scale(len));
        let half_w = 0.018 * (1.0 - life * 0.4);

        let a = p0.sub(perp.scale(half_w)).0;
        let b = p0.add(perp.scale(half_w)).0;
        let c = p1.add(perp.scale(half_w * 0.3)).0;
        let d = p1.sub(perp.scale(half_w * 0.3)).0;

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
// Zero-Extra-Dependency Binary glTF 2.0 (`.glb`) Mesh Loader
// ---------------------------------------------------------------------------

/// Parse a binary glTF 2.0 (`.glb`) file into merged `MeshData` (`POSITION`, `NORMAL`, `TEXCOORD_0`, `indices`).
pub fn parse_glb_mesh(bytes: &[u8]) -> Result<MeshData> {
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

    let mut all_verts = Vec::new();
    let mut all_indices = Vec::new();

    for mesh in meshes {
        let Some(prims) = mesh.get("primitives").and_then(|v| v.as_array()) else {
            continue;
        };
        for prim in prims {
            let mode = prim.get("mode").and_then(|v| v.as_u64()).unwrap_or(4);
            if mode != 4 {
                continue; // Only triangle-list primitives (mode 4) are rendered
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
            if v_count > 0 && v_count.saturating_sub(1).saturating_mul(pos_stride).saturating_add(12) > pos_raw.len() {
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

            let base_vertex = all_verts.len() as u32;
            for vi in 0..v_count {
                let po = vi * pos_stride;
                if po + 12 > pos_raw.len() {
                    bail!("GLB POSITION truncated at vertex {vi}");
                }
                let pos = [
                    f32::from_le_bytes(pos_raw[po..po + 4].try_into().unwrap()),
                    f32::from_le_bytes(pos_raw[po + 4..po + 8].try_into().unwrap()),
                    f32::from_le_bytes(pos_raw[po + 8..po + 12].try_into().unwrap()),
                ];
                let normal = if let Some((nr, nc, nst, 5126)) = norm_data {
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
                all_verts.push(Vertex3D { pos, normal, uv });
            }

            let had_normals = norm_data.is_some();
            let prim_idx_start = all_indices.len();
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
                    let global_idx = base_vertex
                        .checked_add(idx_val)
                        .context("GLB vertex index u32 overflow")?;
                    all_indices.push(global_idx);
                }
            } else {
                for k in 0..v_count as u32 {
                    let global_idx = base_vertex
                        .checked_add(k)
                        .context("GLB vertex index u32 overflow")?;
                    all_indices.push(global_idx);
                }
            }

            // Recompute smooth-accumulated triangle normals when GLB omitted NORMAL attribute
            if !had_normals {
                let mut acc = vec![[0.0_f32; 3]; v_count];
                for tri in all_indices[prim_idx_start..].chunks_exact(3) {
                    let i0 = (tri[0] - base_vertex) as usize;
                    let i1 = (tri[1] - base_vertex) as usize;
                    let i2 = (tri[2] - base_vertex) as usize;
                    let p0 = Vec3(all_verts[tri[0] as usize].pos);
                    let p1 = Vec3(all_verts[tri[1] as usize].pos);
                    let p2 = Vec3(all_verts[tri[2] as usize].pos);
                    let fnrm = p1.sub(p0).cross(p2.sub(p0));
                    for idx in [i0, i1, i2] {
                        acc[idx][0] += fnrm.0[0];
                        acc[idx][1] += fnrm.0[1];
                        acc[idx][2] += fnrm.0[2];
                    }
                }
                for (vi, sum) in acc.into_iter().enumerate() {
                    let n = Vec3(sum).normalize().0;
                    all_verts[(base_vertex as usize) + vi].normal = n;
                }
            }
        }
    }

    if all_verts.is_empty() {
        bail!("GLB contained no valid mesh geometry");
    }

    Ok(MeshData {
        vertices: all_verts,
        indices: all_indices,
    })
}
