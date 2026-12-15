//! Pure-Rust Vulkan GLSL ES 3.00 / Shadertoy / WGSL procedural shader execution engine.
//!
//! Compiles `gokayfem/glsl-studies`, `shader-skills` / Shadertoy (`mainImage`), and native WGSL
//! fragment shaders via `naga 30` (`glsl-in` -> `valid` -> `wgsl-out`) into headless Vulkan
//! `wgpu` pipelines with automatic custom uniform reflection (`uLightMode`, `uCamMode`, `uOpen`,
//! `uSlide`, etc.), Y-flip normalization, `iChannel0..3` texture routing, and Cowrie fail-closed
//! asset resolution.

use crate::anim::eval_anim;
use crate::assets::AssetLibrary;
use crate::cowrie_bundle::ASSET_URI_PREFIX;
use crate::ir::AnimValue;
use anyhow::{Context, Result, anyhow, bail};
use bytemuck::{Pod, Zeroable};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Component, Path, PathBuf};

/// Prefix for resolving gallery shaders from `shaders/gallery/`.
pub const SHADER_URI_PREFIX: &str = "shader://";

/// Maximum number of `vec4<f32>` custom uniform slots (`16 * 4 = 64` scalar floats).
pub const MAX_CUSTOM_UNIFORM_SLOTS: usize = 16;

fn default_one() -> AnimValue {
    AnimValue::Constant(1.0)
}

fn default_true() -> bool {
    true
}

fn default_mouse() -> [AnimValue; 4] {
    [
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
        AnimValue::Constant(0.0),
    ]
}

/// Composite blend mode when layering a procedural shader onto the HDR scene buffer.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ShaderBlendMode {
    #[default]
    Replace,
    Alpha,
    Add,
    Screen,
    Multiply,
}

impl ShaderBlendMode {
    pub fn gpu_id(self) -> u32 {
        match self {
            Self::Replace => 0,
            Self::Alpha => 1,
            Self::Add => 2,
            Self::Screen => 3,
            Self::Multiply => 4,
        }
    }
}

/// Declarative procedural shader layer attached to a `SceneIr`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct ShaderLayerConfig {
    /// Shader URI or path: `shader://<collection>/<slug>`, `asset://<name>`, or trusted local `.glsl`/`.frag`/`.wgsl`.
    pub src: String,
    /// Optional inline GLSL ES 3.00 / Shadertoy / WGSL source code (takes priority over `src` when non-empty).
    pub inline: Option<String>,
    /// Static time offset in seconds added to animated playback time.
    pub time_offset: f64,
    /// Animated playback speed multiplier (default `1.0`).
    #[serde(default = "default_one")]
    pub speed: AnimValue,
    /// Animated layer opacity `[0.0, 1.0]` (default `1.0`).
    #[serde(default = "default_one")]
    pub opacity: AnimValue,
    /// Blend mode against scene base color (default `Replace`).
    pub blend_mode: ShaderBlendMode,
    /// Custom shader uniforms animated over frames (e.g., `uLightMode`, `uCamMode`, `uOpen`, `uSlide`, `uEye.x`).
    pub uniforms: BTreeMap<String, AnimValue>,
    /// Shadertoy `iMouse` (`[x, y, click_x, click_y]`, default `[0, 0, 0, 0]`).
    #[serde(default = "default_mouse")]
    pub mouse: [AnimValue; 4],
    /// Optional `iChannel0..3` textures (images, `asset://`, `procedural://`, or MP4/MOV video B-roll URIs).
    pub channels: [Option<String>; 4],
    /// Flip `gl_FragCoord.y` so WebGL2/Shadertoy bottom-left `(0, 0)` renders right-side-up in Vulkan (default `true`).
    #[serde(default = "default_true")]
    pub y_flip: bool,
}

impl Default for ShaderLayerConfig {
    fn default() -> Self {
        Self {
            src: String::new(),
            inline: None,
            time_offset: 0.0,
            speed: default_one(),
            opacity: default_one(),
            blend_mode: ShaderBlendMode::Replace,
            uniforms: BTreeMap::new(),
            mouse: default_mouse(),
            channels: [None, None, None, None],
            y_flip: true,
        }
    }
}

/// Detected shader dialect.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ShaderDialect {
    GlslStudy,
    Shadertoy,
    Wgsl,
}

/// Reflected custom uniform value type.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReflectedUniformType {
    Float,
    Int,
    Bool,
    Vec2,
    Vec3,
    Vec4,
}

/// Metadata for a reflected custom uniform packed into `VcShaderBuiltins.custom[slot]`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReflectedUniform {
    pub name: String,
    pub ty: ReflectedUniformType,
    pub slot: usize,
    pub component: usize,
    pub default_val: f32,
}

/// Result of compiling a GLSL ES 3.00 / Shadertoy / WGSL shader to validated WGSL.
#[derive(Debug, Clone)]
pub struct CompiledShaderProgram {
    pub wgsl: String,
    pub dialect: ShaderDialect,
    pub uniforms: Vec<ReflectedUniform>,
    pub uses_channels: bool,
    pub vertex_entry: String,
    pub fragment_entry: String,
}

/// GPU report returned by [`crate::cinema_gpu::render_shader_still_png`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ShaderRenderReport {
    pub adapter_name: String,
    pub adapter_backend: String,
    pub width: u32,
    pub height: u32,
    pub time_sec: f64,
    pub dialect: ShaderDialect,
    pub uniforms: Vec<ReflectedUniform>,
    pub uses_channels: bool,
    pub compile_ms: f64,
    pub render_ms: f64,
    pub total_ms: f64,
    pub out_png: PathBuf,
}

/// GPU uniform buffer matching `layout(set = 0, binding = 0) uniform VcShaderBuiltins` (`std140`, 400 bytes).
#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
pub struct ShaderBuiltinsUniforms {
    /// `[width, height, aspect, time_sec]`
    pub res_time: [f32; 4],
    /// `[time_delta, fps, frame_index, y_flip_flag]`
    pub delta_fps_frame_flip: [f32; 4],
    /// Shadertoy `iMouse` (`[x, y, click_x, click_y]`)
    pub mouse: [f32; 4],
    /// Shadertoy `iDate` (`[year, month, day, seconds]`)
    pub date: [f32; 4],
    /// Shadertoy `iChannelTime[0..3]`
    pub channel_time: [f32; 4],
    /// Shadertoy `iChannelResolution[0..3]` (`xyz` = width, height, 1.0)
    pub channel_res: [[f32; 4]; 4],
    /// Packed reflected custom uniforms (16 `vec4<f32>` slots = 64 floats).
    pub custom: [[f32; 4]; MAX_CUSTOM_UNIFORM_SLOTS],
}

/// Evaluate all built-in and reflected custom shader uniforms for a frame or explicit timestamp.
pub fn eval_shader_uniforms(
    cfg: &ShaderLayerConfig,
    program: &CompiledShaderProgram,
    width: u32,
    height: u32,
    frame: u32,
    fps: f64,
    time_sec_override: Option<f64>,
    channel_dims: [(u32, u32); 4],
) -> ShaderBuiltinsUniforms {
    let f = frame as f64;
    let fps_safe = fps.max(1.0);
    let speed = eval_anim(&cfg.speed, f, fps_safe);
    let base_t = time_sec_override.unwrap_or(f / fps_safe);
    let t_sec = (base_t * speed + cfg.time_offset) as f32;
    let dt = (1.0 / fps_safe) as f32;
    let w = width.max(1) as f32;
    let h = height.max(1) as f32;

    let mouse = [
        eval_anim(&cfg.mouse[0], f, fps_safe) as f32,
        eval_anim(&cfg.mouse[1], f, fps_safe) as f32,
        eval_anim(&cfg.mouse[2], f, fps_safe) as f32,
        eval_anim(&cfg.mouse[3], f, fps_safe) as f32,
    ];

    let mut channel_res = [[1.0_f32, 1.0, 1.0, 0.0]; 4];
    for (idx, (cw, ch)) in channel_dims.iter().enumerate() {
        channel_res[idx] = [(*cw).max(1) as f32, (*ch).max(1) as f32, 1.0, 0.0];
    }

    let mut custom = [[0.0_f32; 4]; MAX_CUSTOM_UNIFORM_SLOTS];
    for u in &program.uniforms {
        if u.slot >= MAX_CUSTOM_UNIFORM_SLOTS {
            continue;
        }
        match u.ty {
            ReflectedUniformType::Float
            | ReflectedUniformType::Int
            | ReflectedUniformType::Bool => {
                let val = cfg
                    .uniforms
                    .get(&u.name)
                    .map(|av| eval_anim(av, f, fps_safe) as f32)
                    .unwrap_or(u.default_val);
                if u.component < 4 {
                    custom[u.slot][u.component] = val;
                }
            }
            ReflectedUniformType::Vec2
            | ReflectedUniformType::Vec3
            | ReflectedUniformType::Vec4 => {
                let count = match u.ty {
                    ReflectedUniformType::Vec2 => 2,
                    ReflectedUniformType::Vec3 => 3,
                    ReflectedUniformType::Vec4 => 4,
                    _ => 1,
                };
                let splat = cfg
                    .uniforms
                    .get(&u.name)
                    .map(|av| eval_anim(av, f, fps_safe) as f32)
                    .unwrap_or(u.default_val);
                let suffixes_dot = [".x", ".y", ".z", ".w"];
                let suffixes_rgb = [".r", ".g", ".b", ".a"];
                let suffixes_us = ["_x", "_y", "_z", "_w"];
                let suffixes_idx = ["[0]", "[1]", "[2]", "[3]"];
                for c in 0..count {
                    let dst_c = u.component + c;
                    if dst_c >= 4 {
                        break;
                    }
                    let val = cfg
                        .uniforms
                        .get(&format!("{}{}", u.name, suffixes_dot[c]))
                        .or_else(|| cfg.uniforms.get(&format!("{}{}", u.name, suffixes_rgb[c])))
                        .or_else(|| cfg.uniforms.get(&format!("{}{}", u.name, suffixes_us[c])))
                        .or_else(|| cfg.uniforms.get(&format!("{}{}", u.name, suffixes_idx[c])))
                        .map(|av| eval_anim(av, f, fps_safe) as f32)
                        .unwrap_or(splat);
                    custom[u.slot][dst_c] = val;
                }
            }
        }
    }

    ShaderBuiltinsUniforms {
        res_time: [w, h, w / h, t_sec],
        delta_fps_frame_flip: [
            dt,
            fps_safe as f32,
            frame as f32,
            if cfg.y_flip { 1.0 } else { 0.0 },
        ],
        mouse,
        date: [2026.0, 1.0, 1.0, t_sec.rem_euclid(86_400.0)],
        channel_time: [t_sec, t_sec, t_sec, t_sec],
        channel_res,
        custom,
    }
}

/// Candidate root directories for resolving `shader://<collection>/<slug>`.
fn gallery_search_roots() -> Vec<PathBuf> {
    let mut roots = Vec::new();
    if let Ok(env_dir) = std::env::var("VIDEO_CORTEX_SHADERS_DIR") {
        let trimmed = env_dir.trim();
        if !trimmed.is_empty() {
            roots.push(PathBuf::from(trimmed));
        }
    }
    roots.push(PathBuf::from("./shaders/gallery"));
    roots.push(PathBuf::from("/home/omen/video-cortex/shaders/gallery"));
    if let Some(manifest_root) = Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
    {
        let repo_gallery = manifest_root.join("shaders/gallery");
        if !roots.contains(&repo_gallery) {
            roots.push(repo_gallery);
        }
    }
    roots
}

fn validate_relative_shader_uri(rel: &str) -> Result<Vec<&str>> {
    let trimmed = rel.trim().trim_start_matches('/');
    if trimmed.is_empty() {
        bail!("Empty shader:// URI path");
    }
    if trimmed.contains('\\') || trimmed.contains('\0') {
        bail!("Invalid characters in shader:// URI `{rel}`");
    }
    let mut parts = Vec::new();
    for seg in trimmed.split('/') {
        if seg.is_empty() || seg == "." || seg == ".." {
            bail!("Unsafe path segment `{seg}` in shader:// URI `{rel}`");
        }
        parts.push(seg);
    }
    let p = Path::new(trimmed);
    for comp in p.components() {
        match comp {
            Component::Normal(_) => {}
            _ => bail!("Disallowed path component in shader:// URI `{rel}`"),
        }
    }
    Ok(parts)
}

/// Resolve shader source code from `inline`, `shader://<collection>/<slug>`, `asset://<name>`,
/// or a trusted local filesystem path (enforcing fail-closed policy when `!assets.allow_external_fs()`).
pub fn resolve_shader_source(cfg: &ShaderLayerConfig, assets: &AssetLibrary) -> Result<String> {
    if let Some(inline) = &cfg.inline
        && !inline.trim().is_empty()
    {
        return Ok(inline.clone());
    }

    let src = cfg.src.trim();
    if src.is_empty() {
        bail!("ShaderLayerConfig requires either non-empty `inline` source or `src` URI/path");
    }

    if let Some(rel) = src.strip_prefix(SHADER_URI_PREFIX) {
        let parts = validate_relative_shader_uri(rel)?;
        let rel_norm = parts.join("/");

        // Allow embedded Cowrie shader assets even when external FS is disabled.
        if !assets.allow_external_fs() {
            for emb_key in [
                format!("{ASSET_URI_PREFIX}{rel_norm}"),
                format!("{ASSET_URI_PREFIX}{rel_norm}.glsl"),
                format!("{ASSET_URI_PREFIX}shaders/{rel_norm}"),
                format!("{ASSET_URI_PREFIX}shaders/{rel_norm}.glsl"),
            ] {
                if let Ok(bytes) = assets.load_bytes(&emb_key) {
                    return String::from_utf8(bytes)
                        .with_context(|| format!("Embedded shader `{emb_key}` is not valid UTF-8"));
                }
            }
            bail!(
                "Refused external gallery shader `{src}` under untrusted/tainted Cowrie trust policy (embed via `inline` or `asset://`)"
            );
        }

        let has_known_ext = matches!(
            Path::new(&rel_norm)
                .extension()
                .and_then(|e| e.to_str())
                .map(|e| e.to_ascii_lowercase())
                .as_deref(),
            Some("glsl" | "frag" | "wgsl" | "fs")
        );

        let mut rel_candidates: Vec<PathBuf> = Vec::new();
        if has_known_ext {
            rel_candidates.push(PathBuf::from(&rel_norm));
        } else {
            rel_candidates.push(PathBuf::from(format!("{rel_norm}.glsl")));
            rel_candidates.push(PathBuf::from(format!("{rel_norm}.wgsl")));
            rel_candidates.push(PathBuf::from(format!("{rel_norm}.frag")));
            rel_candidates.push(PathBuf::from(&rel_norm));
            if parts.len() == 2 {
                // Support upstream `glsl-studies` layout (`<collection>/lib/<slug>.glsl` and `<collection>/animated/<slug>.glsl`)
                rel_candidates.push(PathBuf::from(format!("{}/lib/{}.glsl", parts[0], parts[1])));
                rel_candidates.push(PathBuf::from(format!(
                    "{}/animated/{}.glsl",
                    parts[0], parts[1]
                )));
            }
        }

        let roots = gallery_search_roots();
        for root in &roots {
            if !root.is_dir() {
                continue;
            }
            let Ok(canon_root) = root.canonicalize() else {
                continue;
            };
            for cand_rel in &rel_candidates {
                let candidate = root.join(cand_rel);
                if candidate.is_file() {
                    let canon = candidate.canonicalize().with_context(|| {
                        format!("Failed canonicalizing shader path {}", candidate.display())
                    })?;
                    if !canon.starts_with(&canon_root) {
                        bail!("Resolved shader path `{}` escaped gallery root", canon.display());
                    }
                    return std::fs::read_to_string(&canon).with_context(|| {
                        format!("Failed reading gallery shader `{src}` from {}", canon.display())
                    });
                }
            }
        }

        bail!(
            "Gallery shader `{src}` not found in any search directory ({})",
            roots
                .iter()
                .map(|p| p.display().to_string())
                .collect::<Vec<_>>()
                .join(", ")
        );
    }

    // `asset://` (allowed even when tainted) OR trusted local filesystem path (enforces `allow_external_fs`).
    let bytes = assets
        .load_bytes(src)
        .with_context(|| format!("Failed loading shader source `{src}`"))?;
    String::from_utf8(bytes)
        .with_context(|| format!("Shader source `{src}` is not valid UTF-8 text"))
}

// ---------------------------------------------------------------------------
// GLSL ES 3.00 / Shadertoy -> Vulkan GLSL 450 -> Naga WGSL Compiler
// ---------------------------------------------------------------------------

const FULLSCREEN_VS_MAIN: &str = r#"@vertex
fn vs_main(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> {
    var positions = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    return vec4<f32>(positions[vid], 0.0, 1.0);
}
"#;

const FULLSCREEN_VC_VS_MAIN: &str = r#"@vertex
fn vc_vs_main(@builtin(vertex_index) vid: u32) -> @builtin(position) vec4<f32> {
    var positions = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    return vec4<f32>(positions[vid], 0.0, 1.0);
}
"#;

const VC_ISNAN_POLYFILL: &str = r#"bool vc_isnan(float x) { return x != x; }
bvec2 vc_isnan(vec2 x) { return bvec2(x.x != x.x, x.y != x.y); }
bvec3 vc_isnan(vec3 x) { return bvec3(x.x != x.x, x.y != x.y, x.z != x.z); }
bvec4 vc_isnan(vec4 x) { return bvec4(x.x != x.x, x.y != x.y, x.z != x.z, x.w != x.w); }
"#;

const VC_ISINF_POLYFILL: &str = r#"bool vc_isinf(float x) { return abs(x) > 3.4028234e38; }
bvec2 vc_isinf(vec2 x) { return greaterThan(abs(x), vec2(3.4028234e38)); }
bvec3 vc_isinf(vec3 x) { return greaterThan(abs(x), vec3(3.4028234e38)); }
bvec4 vc_isinf(vec4 x) { return greaterThan(abs(x), vec4(3.4028234e38)); }
"#;

const VC_OUTER_PRODUCT_POLYFILL: &str = r#"mat2 vc_outerProduct(vec2 c, vec2 r) { return mat2(c * r.x, c * r.y); }
mat3 vc_outerProduct(vec3 c, vec3 r) { return mat3(c * r.x, c * r.y, c * r.z); }
mat4 vc_outerProduct(vec4 c, vec4 r) { return mat4(c * r.x, c * r.y, c * r.z, c * r.w); }
mat2x3 vc_outerProduct(vec3 c, vec2 r) { return mat2x3(c * r.x, c * r.y); }
mat3x2 vc_outerProduct(vec2 c, vec3 r) { return mat3x2(c * r.x, c * r.y, c * r.z); }
mat2x4 vc_outerProduct(vec4 c, vec2 r) { return mat2x4(c * r.x, c * r.y); }
mat4x2 vc_outerProduct(vec2 c, vec4 r) { return mat4x2(c * r.x, c * r.y, c * r.z, c * r.w); }
mat3x4 vc_outerProduct(vec4 c, vec3 r) { return mat3x4(c * r.x, c * r.y, c * r.z); }
mat4x3 vc_outerProduct(vec3 c, vec4 r) { return mat4x3(c * r.x, c * r.y, c * r.z, c * r.w); }
"#;

#[inline]
fn is_glsl_value_type(ident: &str) -> bool {
    matches!(
        ident,
        "float"
            | "int"
            | "uint"
            | "bool"
            | "vec2"
            | "vec3"
            | "vec4"
            | "ivec2"
            | "ivec3"
            | "ivec4"
            | "uvec2"
            | "uvec3"
            | "uvec4"
            | "bvec2"
            | "bvec3"
            | "bvec4"
            | "mat2"
            | "mat3"
            | "mat4"
            | "mat2x2"
            | "mat2x3"
            | "mat2x4"
            | "mat3x2"
            | "mat3x3"
            | "mat3x4"
            | "mat4x2"
            | "mat4x3"
            | "mat4x4"
    )
}

fn matrix_col_vec_type(mat_ty: &str) -> Option<&'static str> {
    match mat_ty {
        "mat2" | "mat2x2" | "mat3x2" | "mat4x2" => Some("vec2"),
        "mat3" | "mat3x3" | "mat2x3" | "mat4x3" => Some("vec3"),
        "mat4" | "mat4x4" | "mat2x4" | "mat3x4" => Some("vec4"),
        _ => None,
    }
}

/// Split multi-declarator array declarations (`float a[9], b[10];` -> `float a[9]; float b[10];`)
/// to work around a Naga 30 GLSL parser bug where `[N]` leaks onto subsequent comma-separated declarators.
fn split_multi_array_declarations(src: &str) -> String {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 128);
    let mut i = 0usize;
    let mut stmt_start = 0usize;
    let mut paren_depth = 0i32;

    let flush_stmt = |segment: &str, out: &mut String| {
        if let Some(rewritten) = try_split_array_decl_stmt(segment) {
            out.push_str(&rewritten);
        } else {
            out.push_str(segment);
        }
    };

    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            continue;
        }
        if bytes[i] == b'#' && (i == 0 || bytes[i - 1] == b'\n') {
            if i > stmt_start {
                out.push_str(&src[stmt_start..i]);
            }
            let pstart = i;
            while i < len {
                if bytes[i] == b'\\' && i + 1 < len && bytes[i + 1] == b'\n' {
                    i += 2;
                } else if bytes[i] == b'\n' {
                    i += 1;
                    break;
                } else {
                    i += 1;
                }
            }
            out.push_str(&src[pstart..i]);
            stmt_start = i;
            continue;
        }
        match bytes[i] {
            b'(' => paren_depth += 1,
            b')' => paren_depth = (paren_depth - 1).max(0),
            b'{' | b'}' if paren_depth == 0 => {
                out.push_str(&src[stmt_start..=i]);
                stmt_start = i + 1;
            }
            b';' if paren_depth == 0 => {
                flush_stmt(&src[stmt_start..=i], &mut out);
                stmt_start = i + 1;
            }
            _ => {}
        }
        i += 1;
    }
    if stmt_start < len {
        out.push_str(&src[stmt_start..]);
    }
    out
}

fn try_split_array_decl_stmt(segment: &str) -> Option<String> {
    // Preserve leading whitespace/comments verbatim
    let bytes = segment.as_bytes();
    let mut start = 0usize;
    while start < bytes.len() {
        if bytes[start].is_ascii_whitespace() {
            start += 1;
        } else if start + 1 < bytes.len() && bytes[start] == b'/' && bytes[start + 1] == b'/' {
            start += 2;
            while start < bytes.len() && bytes[start] != b'\n' {
                start += 1;
            }
        } else if start + 1 < bytes.len() && bytes[start] == b'/' && bytes[start + 1] == b'*' {
            start += 2;
            while start + 1 < bytes.len() && !(bytes[start] == b'*' && bytes[start + 1] == b'/') {
                start += 1;
            }
            start = (start + 2).min(bytes.len());
        } else {
            break;
        }
    }
    let prefix = &segment[..start];
    let core = segment[start..].trim();
    if !core.ends_with(';') || !core.contains('[') || !core.contains(',') || core.contains('=') || core.contains('(') {
        return None;
    }
    let body = core.trim_end_matches(';').trim();

    // Parse optional `const` + type name
    let mut rest = body;
    let mut qual = "";
    if let Some(after) = strip_keyword_prefix(rest, "const") {
        qual = "const ";
        rest = after.trim_start();
    }
    let ty_end = rest
        .bytes()
        .position(|b| !is_ident_char(b))
        .unwrap_or(rest.len());
    if ty_end == 0 {
        return None;
    }
    let ty = &rest[..ty_end];
    if !is_glsl_value_type(ty) {
        return None;
    }
    let decls_str = rest[ty_end..].trim();
    if decls_str.is_empty() {
        return None;
    }

    let parts: Vec<&str> = decls_str.split(',').map(str::trim).collect();
    if parts.len() < 2 {
        return None;
    }
    let mut saw_array = false;
    for p in &parts {
        if p.is_empty() {
            return None;
        }
        if let Some(lb) = p.find('[') {
            if !p.ends_with(']') {
                return None;
            }
            let name = p[..lb].trim();
            if name.is_empty() || !name.bytes().all(is_ident_char) {
                return None;
            }
            saw_array = true;
        } else if !p.bytes().all(is_ident_char) {
            return None;
        }
    }
    if !saw_array {
        return None;
    }

    let mut out = String::with_capacity(segment.len() + parts.len() * 12);
    out.push_str(prefix);
    for (idx, p) in parts.iter().enumerate() {
        if idx > 0 {
            out.push(' ');
        }
        out.push_str(qual);
        out.push_str(ty);
        out.push(' ');
        out.push_str(p);
        out.push(';');
    }
    Some(out)
}

/// Scan matrix variable declarations (`mat2`/`mat3`/`mat4`/...) and rewrite matrix column swizzle
/// assignments (`M[i].xy = rhs;` -> `{ vec3 _vc_mc = M[i]; _vc_mc.xy = rhs; M[i] = _vc_mc; }`)
/// because Naga 30's GLSL frontend rejects swizzle writes directly on matrix column accesses.
fn rewrite_matrix_column_swizzle_assign(src: &str) -> String {
    let stripped = strip_comments_preserve_newlines(src);
    let mut mat_vars: HashMap<String, &'static str> = HashMap::new();
    let sbytes = stripped.as_bytes();
    let slen = sbytes.len();
    let mut k = 0usize;
    while k < slen {
        if is_ident_start(sbytes[k]) {
            let start = k;
            k += 1;
            while k < slen && is_ident_char(sbytes[k]) {
                k += 1;
            }
            let ident = &stripped[start..k];
            if let Some(col_ty) = matrix_col_vec_type(ident) {
                let next = skip_ws_and_comments(sbytes, k);
                if next < slen && is_ident_start(sbytes[next]) {
                    let mut v_end = next + 1;
                    while v_end < slen && is_ident_char(sbytes[v_end]) {
                        v_end += 1;
                    }
                    let vname = &stripped[next..v_end];
                    let after_v = skip_ws_and_comments(sbytes, v_end);
                    // Exclude function definitions (`mat3 foo(`)
                    if after_v < slen && sbytes[after_v] != b'(' {
                        mat_vars.insert(vname.to_string(), col_ty);
                    }
                }
            }
            continue;
        }
        k += 1;
    }

    if mat_vars.is_empty() {
        return src.to_string();
    }

    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 128);
    let mut i = 0usize;
    let mut stmt_start = 0usize;
    let mut paren_depth = 0i32;

    let try_rewrite = |segment: &str, mat_vars: &HashMap<String, &'static str>| -> Option<String> {
        let b = segment.as_bytes();
        let mut s = 0usize;
        while s < b.len() {
            if b[s].is_ascii_whitespace() {
                s += 1;
            } else if s + 1 < b.len() && b[s] == b'/' && b[s + 1] == b'/' {
                s += 2;
                while s < b.len() && b[s] != b'\n' {
                    s += 1;
                }
            } else if s + 1 < b.len() && b[s] == b'/' && b[s + 1] == b'*' {
                s += 2;
                while s + 1 < b.len() && !(b[s] == b'*' && b[s + 1] == b'/') {
                    s += 1;
                }
                s = (s + 2).min(b.len());
            } else {
                break;
            }
        }
        let prefix = &segment[..s];
        let core = segment[s..].trim();
        if !core.ends_with(';') {
            return None;
        }
        let body = core.trim_end_matches(';').trim();
        let bb = body.as_bytes();
        if bb.is_empty() || !is_ident_start(bb[0]) {
            return None;
        }
        let mut p = 1usize;
        while p < bb.len() && is_ident_char(bb[p]) {
            p += 1;
        }
        let mat_name = &body[..p];
        let &col_ty = mat_vars.get(mat_name)?;

        p = skip_ws_and_comments(bb, p);
        if p >= bb.len() || bb[p] != b'[' {
            return None;
        }
        let idx_start = p + 1;
        let mut bdepth = 1i32;
        p += 1;
        while p < bb.len() && bdepth > 0 {
            match bb[p] {
                b'[' => bdepth += 1,
                b']' => bdepth -= 1,
                _ => {}
            }
            p += 1;
        }
        if bdepth != 0 {
            return None;
        }
        let idx_expr = body[idx_start..p - 1].trim();
        p = skip_ws_and_comments(bb, p);
        if p >= bb.len() || bb[p] != b'.' {
            return None;
        }
        p += 1;
        let swiz_start = p;
        while p < bb.len() && is_ident_char(bb[p]) {
            p += 1;
        }
        let swiz = &body[swiz_start..p];
        if swiz.is_empty()
            || swiz.len() > 4
            || !swiz
                .bytes()
                .all(|c| matches!(c, b'x' | b'y' | b'z' | b'w' | b'r' | b'g' | b'b' | b'a'))
        {
            return None;
        }
        p = skip_ws_and_comments(bb, p);
        let rest = &body[p..];
        let (op, rhs) = if let Some(r) = rest.strip_prefix("+=") {
            ("+=", r)
        } else if let Some(r) = rest.strip_prefix("-=") {
            ("-=", r)
        } else if let Some(r) = rest.strip_prefix("*=") {
            ("*=", r)
        } else if let Some(r) = rest.strip_prefix("/=") {
            ("/=", r)
        } else if let Some(r) = rest.strip_prefix('=') && !r.starts_with('=') {
            ("=", r)
        } else {
            return None;
        };
        let rhs = rhs.trim();
        if rhs.is_empty() {
            return None;
        }
        Some(format!(
            "{prefix}{{ {col_ty} _vc_mc = {mat_name}[{idx_expr}]; _vc_mc.{swiz} {op} {rhs}; {mat_name}[{idx_expr}] = _vc_mc; }}"
        ))
    };

    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            continue;
        }
        if bytes[i] == b'#' && (i == 0 || bytes[i - 1] == b'\n') {
            if i > stmt_start {
                out.push_str(&src[stmt_start..i]);
            }
            let pstart = i;
            while i < len {
                if bytes[i] == b'\\' && i + 1 < len && bytes[i + 1] == b'\n' {
                    i += 2;
                } else if bytes[i] == b'\n' {
                    i += 1;
                    break;
                } else {
                    i += 1;
                }
            }
            out.push_str(&src[pstart..i]);
            stmt_start = i;
            continue;
        }
        match bytes[i] {
            b'(' => paren_depth += 1,
            b')' => paren_depth = (paren_depth - 1).max(0),
            b'{' | b'}' if paren_depth == 0 => {
                out.push_str(&src[stmt_start..=i]);
                stmt_start = i + 1;
            }
            b';' if paren_depth == 0 => {
                let seg = &src[stmt_start..=i];
                if let Some(rewritten) = try_rewrite(seg, &mat_vars) {
                    out.push_str(&rewritten);
                } else {
                    out.push_str(seg);
                }
                stmt_start = i + 1;
            }
            _ => {}
        }
        i += 1;
    }
    if stmt_start < len {
        out.push_str(&src[stmt_start..]);
    }
    out
}

fn collect_called_functions_in_block(block: &naga::Block, out: &mut Vec<naga::Handle<naga::Function>>) {
    for stmt in block.iter() {
        match stmt {
            naga::Statement::Block(b) => collect_called_functions_in_block(b, out),
            naga::Statement::If { accept, reject, .. } => {
                collect_called_functions_in_block(accept, out);
                collect_called_functions_in_block(reject, out);
            }
            naga::Statement::Switch { cases, .. } => {
                for case in cases {
                    collect_called_functions_in_block(&case.body, out);
                }
            }
            naga::Statement::Loop {
                body, continuing, ..
            } => {
                collect_called_functions_in_block(body, out);
                collect_called_functions_in_block(continuing, out);
            }
            naga::Statement::Call { function, .. } => {
                out.push(*function);
            }
            _ => {}
        }
    }
}

fn remap_block_function_calls(
    block: &mut naga::Block,
    old_to_new: &[naga::Handle<naga::Function>],
) {
    for stmt in block.iter_mut() {
        match stmt {
            naga::Statement::Block(b) => remap_block_function_calls(b, old_to_new),
            naga::Statement::If { accept, reject, .. } => {
                remap_block_function_calls(accept, old_to_new);
                remap_block_function_calls(reject, old_to_new);
            }
            naga::Statement::Switch { cases, .. } => {
                for case in cases {
                    remap_block_function_calls(&mut case.body, old_to_new);
                }
            }
            naga::Statement::Loop {
                body, continuing, ..
            } => {
                remap_block_function_calls(body, old_to_new);
                remap_block_function_calls(continuing, old_to_new);
            }
            naga::Statement::Call { function, .. } => {
                *function = old_to_new[function.index()];
            }
            _ => {}
        }
    }
}

fn remap_function_refs(
    func: &mut naga::Function,
    old_to_new: &[naga::Handle<naga::Function>],
) {
    for (_, expr) in func.expressions.iter_mut() {
        if let naga::Expression::CallResult(ref mut h) = *expr {
            *h = old_to_new[h.index()];
        }
    }
    remap_block_function_calls(&mut func.body, old_to_new);
}

/// Topologically sort `module.functions` so callees always precede callers (fixes GLSL forward
/// function prototypes rejected by `naga::valid::Validator`).
fn topological_sort_functions(module: &mut naga::Module) {
    let n = module.functions.len();
    if n <= 1 {
        return;
    }

    let handles: Vec<naga::Handle<naga::Function>> =
        module.functions.iter().map(|(h, _)| h).collect();
    let mut deps: Vec<Vec<usize>> = vec![Vec::new(); n];
    let mut needs_sort = false;

    for (idx, &h) in handles.iter().enumerate() {
        let mut called = Vec::new();
        collect_called_functions_in_block(&module.functions[h].body, &mut called);
        for (_, expr) in module.functions[h].expressions.iter() {
            if let naga::Expression::CallResult(ch) = *expr {
                called.push(ch);
            }
        }
        for ch in called {
            let cidx = ch.index();
            if cidx >= idx {
                needs_sort = true;
            }
            if !deps[idx].contains(&cidx) {
                deps[idx].push(cidx);
            }
        }
    }

    if !needs_sort {
        return;
    }

    // Post-order DFS topological sort (0=unvisited, 1=visiting, 2=done)
    let mut state = vec![0u8; n];
    let mut order: Vec<usize> = Vec::with_capacity(n);
    fn dfs(u: usize, deps: &[Vec<usize>], state: &mut [u8], order: &mut Vec<usize>) {
        if state[u] != 0 {
            return;
        }
        state[u] = 1;
        for &v in &deps[u] {
            if v < state.len() && state[v] == 0 {
                dfs(v, deps, state, order);
            }
        }
        state[u] = 2;
        order.push(u);
    }
    for i in 0..n {
        if state[i] == 0 {
            dfs(i, &deps, &mut state, &mut order);
        }
    }

    let old_arena = std::mem::take(&mut module.functions);
    let mut slots: Vec<Option<(naga::Function, naga::Span)>> = vec![None; n];
    for (h, f) in old_arena.iter() {
        let span = old_arena.get_span(h);
        slots[h.index()] = Some((f.clone(), span));
    }

    let mut new_arena: naga::Arena<naga::Function> = naga::Arena::new();
    let mut old_to_new: Vec<Option<naga::Handle<naga::Function>>> = vec![None; n];
    for &old_idx in &order {
        if let Some((f, span)) = slots[old_idx].take() {
            let new_h = new_arena.append(f, span);
            old_to_new[old_idx] = Some(new_h);
        }
    }
    let old_to_new: Vec<naga::Handle<naga::Function>> = old_to_new
        .into_iter()
        .map(|h| h.expect("all functions mapped"))
        .collect();

    for (_, func) in new_arena.iter_mut() {
        remap_function_refs(func, &old_to_new);
    }
    for ep in &mut module.entry_points {
        remap_function_refs(&mut ep.function, &old_to_new);
    }
    if let Some(ref mut docs) = module.doc_comments {
        let old_docs = std::mem::take(&mut docs.functions);
        for (old_h, lines) in old_docs {
            if let Some(&new_h) = old_to_new.get(old_h.index()) {
                docs.functions.insert(new_h, lines);
            }
        }
    }
    module.functions = new_arena;
}

/// Spill any vector-component pointer arguments (`v.x`, `(*p).y`) passed to `out`/`inout`
/// function parameters into temporary local variables so emitted WGSL never takes `&vec.x`.
fn spill_vector_component_call_args(module: &mut naga::Module) {
    // Snapshot callee parameter pointer base types: callee_idx -> Vec<Option<Handle<Type>>>
    let callee_ptr_bases: Vec<Vec<Option<naga::Handle<naga::Type>>>> = module
        .functions
        .iter()
        .map(|(_, f)| {
            f.arguments
                .iter()
                .map(|arg| match module.types[arg.ty].inner {
                    naga::TypeInner::Pointer { base, .. } => Some(base),
                    _ => None,
                })
                .collect()
        })
        .collect();

    fn resolve_pointee(
        h: naga::Handle<naga::Expression>,
        expressions: &naga::Arena<naga::Expression>,
        local_variables: &naga::Arena<naga::LocalVariable>,
        arguments: &[naga::FunctionArgument],
        types: &naga::UniqueArena<naga::Type>,
        globals: &naga::Arena<naga::GlobalVariable>,
    ) -> Option<naga::Handle<naga::Type>> {
        match expressions[h] {
            naga::Expression::LocalVariable(lv) => Some(local_variables[lv].ty),
            naga::Expression::GlobalVariable(gv) => Some(globals[gv].ty),
            naga::Expression::FunctionArgument(ai) => {
                let at = arguments.get(ai as usize)?.ty;
                match types[at].inner {
                    naga::TypeInner::Pointer { base, .. } => Some(base),
                    _ => Some(at),
                }
            }
            naga::Expression::AccessIndex { base, index } => {
                let bty = resolve_pointee(base, expressions, local_variables, arguments, types, globals)?;
                match &types[bty].inner {
                    naga::TypeInner::Struct { members, .. } => members.get(index as usize).map(|m| m.ty),
                    naga::TypeInner::Array { base: el, .. } => Some(*el),
                    _ => None,
                }
            }
            naga::Expression::Access { base, .. } => {
                let bty = resolve_pointee(base, expressions, local_variables, arguments, types, globals)?;
                match &types[bty].inner {
                    naga::TypeInner::Array { base: el, .. } => Some(*el),
                    _ => None,
                }
            }
            _ => None,
        }
    }

    fn rewrite_block(
        block: &mut naga::Block,
        expressions: &mut naga::Arena<naga::Expression>,
        local_variables: &mut naga::Arena<naga::LocalVariable>,
        arguments: &[naga::FunctionArgument],
        types: &naga::UniqueArena<naga::Type>,
        globals: &naga::Arena<naga::GlobalVariable>,
        callee_ptr_bases: &[Vec<Option<naga::Handle<naga::Type>>>],
        spill_counter: &mut usize,
    ) {
        let mut new_stmts: Vec<(naga::Statement, naga::Span)> = Vec::with_capacity(block.len());
        let old_block = std::mem::take(block);
        for (mut stmt, span) in old_block.span_into_iter() {
            match &mut stmt {
                naga::Statement::Block(b) => rewrite_block(
                    b,
                    expressions,
                    local_variables,
                    arguments,
                    types,
                    globals,
                    callee_ptr_bases,
                    spill_counter,
                ),
                naga::Statement::If { accept, reject, .. } => {
                    rewrite_block(
                        accept,
                        expressions,
                        local_variables,
                        arguments,
                        types,
                        globals,
                        callee_ptr_bases,
                        spill_counter,
                    );
                    rewrite_block(
                        reject,
                        expressions,
                        local_variables,
                        arguments,
                        types,
                        globals,
                        callee_ptr_bases,
                        spill_counter,
                    );
                }
                naga::Statement::Switch { cases, .. } => {
                    for case in cases {
                        rewrite_block(
                            &mut case.body,
                            expressions,
                            local_variables,
                            arguments,
                            types,
                            globals,
                            callee_ptr_bases,
                            spill_counter,
                        );
                    }
                }
                naga::Statement::Loop {
                    body, continuing, ..
                } => {
                    rewrite_block(
                        body,
                        expressions,
                        local_variables,
                        arguments,
                        types,
                        globals,
                        callee_ptr_bases,
                        spill_counter,
                    );
                    rewrite_block(
                        continuing,
                        expressions,
                        local_variables,
                        arguments,
                        types,
                        globals,
                        callee_ptr_bases,
                        spill_counter,
                    );
                }
                naga::Statement::Call {
                    function,
                    arguments: call_args,
                    ..
                } => {
                    let mut post_stores: Vec<(
                        naga::Handle<naga::Expression>,
                        naga::Handle<naga::Expression>,
                    )> = Vec::new();
                    if let Some(param_bases) = callee_ptr_bases.get(function.index()) {
                        for (idx, arg_h) in call_args.iter_mut().enumerate() {
                            let Some(Some(base_ty)) = param_bases.get(idx) else {
                                continue;
                            };
                            let is_vec_comp = match expressions[*arg_h] {
                                naga::Expression::AccessIndex { base, .. }
                                | naga::Expression::Access { base, .. } => resolve_pointee(
                                    base,
                                    expressions,
                                    local_variables,
                                    arguments,
                                    types,
                                    globals,
                                )
                                .is_some_and(|t| {
                                    matches!(types[t].inner, naga::TypeInner::Vector { .. })
                                }),
                                _ => false,
                            };

                            if is_vec_comp {
                                let orig_arg = *arg_h;
                                let tmp_id = *spill_counter;
                                *spill_counter += 1;
                                let lv = local_variables.append(
                                    naga::LocalVariable {
                                        name: Some(format!("_vc_out_{tmp_id}")),
                                        ty: *base_ty,
                                        init: None,
                                    },
                                    span,
                                );
                                let tmp_ptr = expressions
                                    .append(naga::Expression::LocalVariable(lv), span);
                                let pre_load = expressions.append(
                                    naga::Expression::Load { pointer: orig_arg },
                                    span,
                                );
                                new_stmts.push((
                                    naga::Statement::Emit(naga::Range::new_from_bounds(
                                        pre_load, pre_load,
                                    )),
                                    span,
                                ));
                                new_stmts.push((
                                    naga::Statement::Store {
                                        pointer: tmp_ptr,
                                        value: pre_load,
                                    },
                                    span,
                                ));
                                *arg_h = tmp_ptr;
                                post_stores.push((orig_arg, tmp_ptr));
                            }
                        }
                    }

                    new_stmts.push((stmt, span));
                    for (orig_arg, tmp_ptr) in post_stores {
                        let post_load =
                            expressions.append(naga::Expression::Load { pointer: tmp_ptr }, span);
                        new_stmts.push((
                            naga::Statement::Emit(naga::Range::new_from_bounds(
                                post_load, post_load,
                            )),
                            span,
                        ));
                        new_stmts.push((
                            naga::Statement::Store {
                                pointer: orig_arg,
                                value: post_load,
                            },
                            span,
                        ));
                    }
                    continue;
                }
                _ => {}
            }
            new_stmts.push((stmt, span));
        }

        for (s, sp) in new_stmts {
            block.push(s, sp);
        }
    }

    let types = &module.types;
    let globals = &module.global_variables;
    for (_, func) in module.functions.iter_mut() {
        let mut counter = 0usize;
        rewrite_block(
            &mut func.body,
            &mut func.expressions,
            &mut func.local_variables,
            &func.arguments,
            types,
            globals,
            &callee_ptr_bases,
            &mut counter,
        );
    }
    for ep in &mut module.entry_points {
        let mut counter = 0usize;
        rewrite_block(
            &mut ep.function.body,
            &mut ep.function.expressions,
            &mut ep.function.local_variables,
            &ep.function.arguments,
            types,
            globals,
            &callee_ptr_bases,
            &mut counter,
        );
    }
}

/// Apply targeted GLSL ES 3.00 -> Naga 30 compatibility normalizations:
/// 1. Unsized `const T name[] = T[](...);` -> sized `const T name[N] = T[N](...);`
/// 2. Array constructor assignment `lhs = T[N](a0, ...);` -> elementwise `{ lhs[0] = a0; ... }`
/// 3. Local `const int NAME = <int>;` used in `[NAME]` array lengths -> literal `[<int>]`
/// 4. Global `const int NAME = <sym> <cmp> <int> ? <t> : <f>;` -> constant-folded integer
/// 5. Struct `==` / `!=` comparisons -> generated `vc_eq_<Struct>(a, b)` helper
fn normalize_glsl_const_and_struct_quirks(src: &str) -> String {
    let mut s = fix_unsized_const_arrays(src);
    s = fix_array_ctor_assignments(&s);
    s = fix_local_const_int_array_sizes(&s);
    s = fix_const_int_ternaries(&s);
    s = fix_struct_equality_ops(&s);
    s
}

fn fix_unsized_const_arrays(src: &str) -> String {
    if !src.contains("[]") {
        return src.to_string();
    }
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 32);
    let mut i = 0usize;

    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            let start = i;
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            out.push_str(&src[start..i]);
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            let start = i;
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            out.push_str(&src[start..i]);
            continue;
        }
        // Match `const <ty> <name>[] = <ty>[](<args>);`
        if bytes[i..].starts_with(b"const")
            && (i == 0 || !is_ident_char(bytes[i - 1]))
            && i + 5 < len
            && !is_ident_char(bytes[i + 5])
        {
            let mut p = skip_ws_and_comments(bytes, i + 5);
            let ty_start = p;
            while p < len && is_ident_char(bytes[p]) {
                p += 1;
            }
            let ty = &src[ty_start..p];
            if is_glsl_value_type(ty) {
                p = skip_ws_and_comments(bytes, p);
                let name_start = p;
                while p < len && is_ident_char(bytes[p]) {
                    p += 1;
                }
                let name = &src[name_start..p];
                p = skip_ws_and_comments(bytes, p);
                if !name.is_empty() && p + 1 < len && bytes[p] == b'[' && bytes[p + 1] == b']' {
                    p = skip_ws_and_comments(bytes, p + 2);
                    if p < len && bytes[p] == b'=' {
                        p = skip_ws_and_comments(bytes, p + 1);
                        let ctor_ty_start = p;
                        while p < len && is_ident_char(bytes[p]) {
                            p += 1;
                        }
                        let ctor_ty = &src[ctor_ty_start..p];
                        p = skip_ws_and_comments(bytes, p);
                        if ctor_ty == ty
                            && p + 1 < len
                            && bytes[p] == b'['
                            && bytes[p + 1] == b']'
                        {
                            p = skip_ws_and_comments(bytes, p + 2);
                            if p < len && bytes[p] == b'(' {
                                let args_start = p + 1;
                                let mut depth = 1i32;
                                p += 1;
                                while p < len && depth > 0 {
                                    match bytes[p] {
                                        b'(' => depth += 1,
                                        b')' => depth -= 1,
                                        _ => {}
                                    }
                                    p += 1;
                                }
                                if depth == 0 {
                                    let args_str = &src[args_start..p - 1];
                                    let count = split_call_args(args_str).len();
                                    if count > 0 {
                                        out.push_str(&format!(
                                            "const {ty} {name}[{count}] = {ty}[{count}]({args_str})"
                                        ));
                                        i = p;
                                        continue;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        out.push(bytes[i] as char);
        i += 1;
    }
    out
}

fn fix_array_ctor_assignments(src: &str) -> String {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 64);
    let mut i = 0usize;
    let mut stmt_start = 0usize;
    let mut paren_depth = 0i32;

    let try_rewrite = |segment: &str| -> Option<String> {
        let b = segment.as_bytes();
        let mut s = 0usize;
        while s < b.len() && b[s].is_ascii_whitespace() {
            s += 1;
        }
        let prefix = &segment[..s];
        let core = segment[s..].trim();
        if !core.ends_with(';') {
            return None;
        }
        let body = core.trim_end_matches(';').trim();
        let eq = body.find('=')?;
        if body[eq..].starts_with("==") || (eq > 0 && matches!(body.as_bytes()[eq - 1], b'!' | b'<' | b'>' | b'+' | b'-' | b'*' | b'/')) {
            return None;
        }
        let lhs = body[..eq].trim();
        let rhs = body[eq + 1..].trim();
        // Exclude declarations (`const float x[6] = ...` or `float x[6] = ...`)
        if lhs.is_empty() || lhs.contains(' ') || lhs.contains('\t') {
            return None;
        }
        let rb = rhs.as_bytes();
        let mut p = 0usize;
        while p < rb.len() && is_ident_char(rb[p]) {
            p += 1;
        }
        let ty = &rhs[..p];
        if !is_glsl_value_type(ty) {
            return None;
        }
        p = skip_ws_and_comments(rb, p);
        if p >= rb.len() || rb[p] != b'[' {
            return None;
        }
        p += 1;
        while p < rb.len() && rb[p] != b']' {
            p += 1;
        }
        if p >= rb.len() {
            return None;
        }
        p = skip_ws_and_comments(rb, p + 1);
        if p >= rb.len() || rb[p] != b'(' || !rhs.ends_with(')') {
            return None;
        }
        let args_str = &rhs[p + 1..rhs.len() - 1];
        let args = split_call_args(args_str);
        if args.is_empty() {
            return None;
        }
        let mut res = String::with_capacity(segment.len() + args.len() * (lhs.len() + 8));
        res.push_str(prefix);
        res.push('{');
        for (idx, a) in args.iter().enumerate() {
            res.push_str(&format!(" {lhs}[{idx}] = {};", a.trim()));
        }
        res.push_str(" }");
        Some(res)
    };

    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            continue;
        }
        if bytes[i] == b'#' && (i == 0 || bytes[i - 1] == b'\n') {
            if i > stmt_start {
                out.push_str(&src[stmt_start..i]);
            }
            let pstart = i;
            while i < len {
                if bytes[i] == b'\\' && i + 1 < len && bytes[i + 1] == b'\n' {
                    i += 2;
                } else if bytes[i] == b'\n' {
                    i += 1;
                    break;
                } else {
                    i += 1;
                }
            }
            out.push_str(&src[pstart..i]);
            stmt_start = i;
            continue;
        }
        match bytes[i] {
            b'(' => paren_depth += 1,
            b')' => paren_depth = (paren_depth - 1).max(0),
            b'{' | b'}' if paren_depth == 0 => {
                out.push_str(&src[stmt_start..=i]);
                stmt_start = i + 1;
            }
            b';' if paren_depth == 0 => {
                let seg = &src[stmt_start..=i];
                if let Some(rewritten) = try_rewrite(seg) {
                    out.push_str(&rewritten);
                } else {
                    out.push_str(seg);
                }
                stmt_start = i + 1;
            }
            _ => {}
        }
        i += 1;
    }
    if stmt_start < len {
        out.push_str(&src[stmt_start..]);
    }
    out
}

fn fix_local_const_int_array_sizes(src: &str) -> String {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 32);
    let mut i = 0usize;
    let mut brace_depth = 0i32;
    let mut local_consts: HashMap<String, String> = HashMap::new();

    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            let start = i;
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            out.push_str(&src[start..i]);
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            let start = i;
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            out.push_str(&src[start..i]);
            continue;
        }

        if bytes[i] == b'{' {
            brace_depth += 1;
            out.push('{');
            i += 1;
            continue;
        }
        if bytes[i] == b'}' {
            brace_depth = (brace_depth - 1).max(0);
            if brace_depth == 0 {
                local_consts.clear();
            }
            out.push('}');
            i += 1;
            continue;
        }

        // Record local `const int NAME = <digits>;`
        if brace_depth > 0
            && bytes[i..].starts_with(b"const")
            && (i == 0 || !is_ident_char(bytes[i - 1]))
            && i + 5 < len
            && !is_ident_char(bytes[i + 5])
        {
            let mut p = skip_ws_and_comments(bytes, i + 5);
            if bytes[p..].starts_with(b"int")
                && p + 3 < len
                && !is_ident_char(bytes[p + 3])
            {
                p = skip_ws_and_comments(bytes, p + 3);
                let ns = p;
                while p < len && is_ident_char(bytes[p]) {
                    p += 1;
                }
                let name = &src[ns..p];
                p = skip_ws_and_comments(bytes, p);
                if !name.is_empty() && p < len && bytes[p] == b'=' {
                    p = skip_ws_and_comments(bytes, p + 1);
                    let vs = p;
                    while p < len && bytes[p].is_ascii_digit() {
                        p += 1;
                    }
                    let val = &src[vs..p];
                    let semi = skip_ws_and_comments(bytes, p);
                    if !val.is_empty() && semi < len && bytes[semi] == b';' {
                        local_consts.insert(name.to_string(), val.to_string());
                    }
                }
            }
        }

        // Replace `[NAME]` with `[VAL]` inside functions when `NAME` is a local `const int`
        if brace_depth > 0 && !local_consts.is_empty() && bytes[i] == b'[' {
            let p = skip_ws_and_comments(bytes, i + 1);
            let mut id_end = p;
            while id_end < len && is_ident_char(bytes[id_end]) {
                id_end += 1;
            }
            let ident = &src[p..id_end];
            let close = skip_ws_and_comments(bytes, id_end);
            if close < len && bytes[close] == b']' {
                if let Some(lit) = local_consts.get(ident) {
                    out.push('[');
                    out.push_str(lit);
                    out.push(']');
                    i = close + 1;
                    continue;
                }
            }
        }

        out.push(bytes[i] as char);
        i += 1;
    }
    out
}

fn fix_const_int_ternaries(src: &str) -> String {
    // Collect simple integer `#define NAME VAL` macros
    let mut defines: HashMap<String, i64> = HashMap::new();
    for line in src.lines() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("#define") {
            let rest = rest.trim_start();
            let mut parts = rest.split_whitespace();
            if let (Some(name), Some(val_raw)) = (parts.next(), parts.next()) {
                let val_clean = val_raw.split("//").next().unwrap_or(val_raw).trim();
                if let Ok(v) = val_clean.parse::<i64>() {
                    defines.insert(name.to_string(), v);
                }
            }
        }
    }
    if defines.is_empty() || !src.contains('?') {
        return src.to_string();
    }

    let eval_atom = |tok: &str, defs: &HashMap<String, i64>| -> Option<i64> {
        let t = tok.trim();
        if let Ok(v) = t.parse::<i64>() {
            Some(v)
        } else {
            defs.get(t).copied()
        }
    };

    let mut out = String::with_capacity(src.len());
    for line in src.split_inclusive('\n') {
        let trimmed = line.trim();
        if trimmed.starts_with("const int ") && trimmed.contains('?') && trimmed.contains(':') {
            // Strip trailing `// comment`
            let (code_part, comment_part) = if let Some(cidx) = line.find("//") {
                (&line[..cidx], &line[cidx..])
            } else {
                (line, "")
            };
            let ct = code_part.trim();
            if let Some(rest) = ct.strip_prefix("const int ")
                && let Some(no_semi) = rest.strip_suffix(';')
                && let Some(eq_pos) = no_semi.find('=')
            {
                let lhs_name = no_semi[..eq_pos].trim();
                let rhs = no_semi[eq_pos + 1..].trim();
                if lhs_name.bytes().all(is_ident_char)
                    && let Some(q_pos) = rhs.find('?')
                    && let Some(c_rel) = rhs[q_pos + 1..].find(':')
                {
                    let cond = rhs[..q_pos].trim().trim_matches(|c| c == '(' || c == ')').trim();
                    let t_branch = rhs[q_pos + 1..q_pos + 1 + c_rel].trim();
                    let f_branch = rhs[q_pos + 1 + c_rel + 1..].trim();
                    let ops = ["==", "!=", ">=", "<=", ">", "<"];
                    let mut folded: Option<bool> = None;
                    for op in ops {
                        if let Some(op_pos) = cond.find(op) {
                            let a = eval_atom(&cond[..op_pos], &defines);
                            let b = eval_atom(&cond[op_pos + op.len()..], &defines);
                            if let (Some(av), Some(bv)) = (a, b) {
                                folded = Some(match op {
                                    "==" => av == bv,
                                    "!=" => av != bv,
                                    ">=" => av >= bv,
                                    "<=" => av <= bv,
                                    ">" => av > bv,
                                    "<" => av < bv,
                                    _ => false,
                                });
                            }
                            break;
                        }
                    }
                    if let Some(is_true) = folded {
                        let chosen = if is_true { t_branch } else { f_branch };
                        if let Ok(iv) = chosen.parse::<i64>() {
                            defines.insert(lhs_name.to_string(), iv);
                        }
                        out.push_str(&format!("const int {lhs_name} = {chosen};"));
                        if !comment_part.is_empty() {
                            out.push(' ');
                            out.push_str(comment_part);
                        } else if line.ends_with('\n') {
                            out.push('\n');
                        }
                        continue;
                    }
                }
            }
        }
        out.push_str(line);
    }
    out
}

fn fix_struct_equality_ops(src: &str) -> String {
    if !src.contains("struct ") || (!src.contains("!=") && !src.contains("==")) {
        return src.to_string();
    }
    // Parse `struct Name { ... };` field names (supporting scalar/vector fields)
    let stripped = strip_comments_preserve_newlines(src);
    let sb = stripped.as_bytes();
    let slen = sb.len();
    let mut struct_fields: HashMap<String, Vec<String>> = HashMap::new();
    let mut i = 0usize;
    while i < slen {
        if sb[i..].starts_with(b"struct")
            && (i == 0 || !is_ident_char(sb[i - 1]))
            && i + 6 < slen
            && !is_ident_char(sb[i + 6])
        {
            let mut p = skip_ws_and_comments(sb, i + 6);
            let ns = p;
            while p < slen && is_ident_char(sb[p]) {
                p += 1;
            }
            let sname = &stripped[ns..p];
            p = skip_ws_and_comments(sb, p);
            if !sname.is_empty() && p < slen && sb[p] == b'{' {
                let body_start = p + 1;
                let mut depth = 1i32;
                p += 1;
                while p < slen && depth > 0 {
                    match sb[p] {
                        b'{' => depth += 1,
                        b'}' => depth -= 1,
                        _ => {}
                    }
                    p += 1;
                }
                if depth == 0 {
                    let body = &stripped[body_start..p - 1];
                    let mut fields = Vec::new();
                    let mut ok = true;
                    for stmt in body.split(';') {
                        let st = stmt.trim();
                        if st.is_empty() {
                            continue;
                        }
                        let ty_end = st
                            .bytes()
                            .position(|b| !is_ident_char(b))
                            .unwrap_or(st.len());
                        let fty = &st[..ty_end];
                        if !is_glsl_value_type(fty) {
                            ok = false;
                            break;
                        }
                        for decl in st[ty_end..].split(',') {
                            let d = decl.trim();
                            if d.is_empty() || d.contains('[') {
                                ok = false;
                                break;
                            }
                            if d.bytes().all(is_ident_char) {
                                fields.push(d.to_string());
                            }
                        }
                        if !ok {
                            break;
                        }
                    }
                    if ok && !fields.is_empty() {
                        struct_fields.insert(sname.to_string(), fields);
                    }
                }
            }
            i = p;
            continue;
        }
        i += 1;
    }
    if struct_fields.is_empty() {
        return src.to_string();
    }

    // Single forward scoped pass: track global struct vars + per-function param/local vars
    // (including non-struct shadowing) so `<lhs> == <rhs>` / `<lhs> != <rhs>` is rewritten ONLY
    // when both operands are genuinely in-scope variables of the same struct type.
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 256);
    let mut needed_helpers: HashSet<String> = HashSet::new();
    let mut global_struct_vars: HashMap<String, String> = HashMap::new();
    let mut local_vars: HashMap<String, Option<String>> = HashMap::new();
    let mut pending_params: HashMap<String, Option<String>> = HashMap::new();
    let mut brace_depth = 0i32;
    let mut p = 0usize;

    let lookup_struct_var = |name: &str,
                             locals: &HashMap<String, Option<String>>,
                             globals: &HashMap<String, String>|
     -> Option<String> {
        if let Some(opt) = locals.get(name) {
            opt.clone()
        } else {
            globals.get(name).cloned()
        }
    };

    while p < len {
        if p + 1 < len && bytes[p] == b'/' && bytes[p + 1] == b'/' {
            let start = p;
            p += 2;
            while p < len && bytes[p] != b'\n' {
                p += 1;
            }
            out.push_str(&src[start..p]);
            continue;
        }
        if p + 1 < len && bytes[p] == b'/' && bytes[p + 1] == b'*' {
            let start = p;
            p += 2;
            while p + 1 < len && !(bytes[p] == b'*' && bytes[p + 1] == b'/') {
                p += 1;
            }
            p = (p + 2).min(len);
            out.push_str(&src[start..p]);
            continue;
        }

        // Capture function parameter list `( ... )` at top level before `{`
        if brace_depth == 0 && bytes[p] == b'(' {
            let mut q = p + 1;
            let mut depth = 1i32;
            while q < len && depth > 0 {
                match bytes[q] {
                    b'(' => depth += 1,
                    b')' => depth -= 1,
                    _ => {}
                }
                q += 1;
            }
            if depth == 0 {
                let params_str = &src[p + 1..q - 1];
                let after = skip_ws_and_comments(bytes, q);
                if after < len && bytes[after] == b'{' {
                    pending_params.clear();
                    for raw_param in params_str.split(',') {
                        let toks: Vec<&str> = raw_param
                            .split_whitespace()
                            .filter(|t| !matches!(*t, "in" | "out" | "inout" | "const"))
                            .collect();
                        if toks.len() >= 2 {
                            let pty = toks[0];
                            let pname = toks[1].split('[').next().unwrap_or(toks[1]);
                            if pname.bytes().all(is_ident_char) {
                                if struct_fields.contains_key(pty) {
                                    pending_params
                                        .insert(pname.to_string(), Some(pty.to_string()));
                                } else {
                                    pending_params.insert(pname.to_string(), None);
                                }
                            }
                        }
                    }
                }
            }
            out.push('(');
            p += 1;
            continue;
        }

        if bytes[p] == b'{' {
            if brace_depth == 0 {
                local_vars.clear();
                local_vars.extend(pending_params.drain());
            }
            brace_depth += 1;
            out.push('{');
            p += 1;
            continue;
        }
        if bytes[p] == b'}' {
            brace_depth = (brace_depth - 1).max(0);
            if brace_depth == 0 {
                local_vars.clear();
                pending_params.clear();
            }
            out.push('}');
            p += 1;
            continue;
        }

        if is_ident_start(bytes[p]) && (p == 0 || bytes[p - 1] != b'.') {
            let ls = p;
            let mut le = p + 1;
            while le < len && is_ident_char(bytes[le]) {
                le += 1;
            }
            let ident = &src[ls..le];

            // Record variable declarations (`StructType name` or `float/int/... name`)
            if struct_fields.contains_key(ident) || is_glsl_value_type(ident) {
                let next = skip_ws_and_comments(bytes, le);
                if next < len && is_ident_start(bytes[next]) {
                    let mut ve = next + 1;
                    while ve < len && is_ident_char(bytes[ve]) {
                        ve += 1;
                    }
                    let vname = &src[next..ve];
                    let after_v = skip_ws_and_comments(bytes, ve);
                    // Exclude function definitions (`Type fn(`) and struct headers
                    if after_v < len && bytes[after_v] != b'(' && bytes[after_v] != b'{' {
                        let is_arr = bytes[after_v] == b'[';
                        if !is_arr {
                            if struct_fields.contains_key(ident) {
                                if brace_depth == 0 {
                                    global_struct_vars
                                        .insert(vname.to_string(), ident.to_string());
                                } else {
                                    local_vars
                                        .insert(vname.to_string(), Some(ident.to_string()));
                                }
                            } else if brace_depth > 0 {
                                local_vars.insert(vname.to_string(), None);
                            }
                        }
                    }
                }
                out.push_str(ident);
                p = le;
                continue;
            }

            // Rewrite `<lhs> == <rhs>` / `<lhs> != <rhs>` when both are in-scope of same struct type
            if brace_depth > 0
                && let Some(st_ty) = lookup_struct_var(ident, &local_vars, &global_struct_vars)
            {
                let op_pos = skip_ws_and_comments(bytes, le);
                let op_opt = if op_pos + 1 < len && bytes[op_pos] == b'!' && bytes[op_pos + 1] == b'='
                {
                    Some(false)
                } else if op_pos + 1 < len && bytes[op_pos] == b'=' && bytes[op_pos + 1] == b'=' {
                    Some(true)
                } else {
                    None
                };
                if let Some(is_eq) = op_opt {
                    let rs = skip_ws_and_comments(bytes, op_pos + 2);
                    if rs < len && is_ident_start(bytes[rs]) {
                        let mut re = rs + 1;
                        while re < len && is_ident_char(bytes[re]) {
                            re += 1;
                        }
                        let rhs = &src[rs..re];
                        if lookup_struct_var(rhs, &local_vars, &global_struct_vars)
                            .as_deref()
                            == Some(st_ty.as_str())
                            && (re >= len || bytes[re] != b'.')
                        {
                            needed_helpers.insert(st_ty.clone());
                            if is_eq {
                                out.push_str(&format!("vc_eq_{st_ty}({ident}, {rhs})"));
                            } else {
                                out.push_str(&format!("(!vc_eq_{st_ty}({ident}, {rhs}))"));
                            }
                            p = re;
                            continue;
                        }
                    }
                }
            }

            out.push_str(ident);
            p = le;
            continue;
        }
        out.push(bytes[p] as char);
        p += 1;
    }

    if needed_helpers.is_empty() {
        return out;
    }

    // Inject each `vc_eq_<Struct>` helper right after its `struct <Struct> { ... };` definition
    let mut final_src = out;
    for st_name in needed_helpers {
        let Some(fields) = struct_fields.get(&st_name) else {
            continue;
        };
        let cmp_expr = fields
            .iter()
            .map(|f| format!("(a.{f} == b.{f})"))
            .collect::<Vec<_>>()
            .join(" && ");
        let helper = format!(
            "\nbool vc_eq_{st_name}({st_name} a, {st_name} b) {{ return {cmp_expr}; }}\n"
        );
        // Find end of `struct <st_name> { ... };`
        let needle = format!("struct {st_name}");
        if let Some(pos) = final_src.find(&needle) {
            let fb = final_src.as_bytes();
            let mut q = pos + needle.len();
            while q < fb.len() && fb[q] != b'{' {
                q += 1;
            }
            if q < fb.len() {
                let mut depth = 1i32;
                q += 1;
                while q < fb.len() && depth > 0 {
                    match fb[q] {
                        b'{' => depth += 1,
                        b'}' => depth -= 1,
                        _ => {}
                    }
                    q += 1;
                }
                while q < fb.len() && fb[q] != b';' {
                    q += 1;
                }
                if q < fb.len() {
                    final_src.insert_str(q + 1, &helper);
                }
            }
        }
    }
    final_src
}

#[inline]
fn is_ident_start(b: u8) -> bool {
    b.is_ascii_alphabetic() || b == b'_'
}

#[inline]
fn is_ident_char(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

/// Strip `//` and `/* ... */` comments (preserving newlines) for clean dialect/token inspection.
fn strip_comments_preserve_newlines(src: &str) -> String {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len);
    let mut i = 0usize;
    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
        } else if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                if bytes[i] == b'\n' {
                    out.push('\n');
                }
                i += 1;
            }
            if i + 1 < len {
                i += 2;
            }
            out.push(' ');
        } else {
            out.push(bytes[i] as char);
            i += 1;
        }
    }
    out
}

fn looks_like_wgsl(src: &str) -> bool {
    let stripped = strip_comments_preserve_newlines(src);
    if stripped.contains("#version") {
        return false;
    }
    stripped.contains("@fragment")
}

fn compile_wgsl_passthrough(source: &str) -> Result<CompiledShaderProgram> {
    let mut wgsl = source.to_string();
    let initial_mod = naga::front::wgsl::parse_str(&wgsl)
        .map_err(|e| anyhow!("WGSL parse error:\n{}", e.emit_to_string(&wgsl)))?;

    let mut vertex_entry = initial_mod
        .entry_points
        .iter()
        .find(|ep| ep.stage == naga::ShaderStage::Vertex)
        .map(|ep| ep.name.clone());
    let fragment_entry = initial_mod
        .entry_points
        .iter()
        .find(|ep| ep.stage == naga::ShaderStage::Fragment)
        .map(|ep| ep.name.clone())
        .context("WGSL shader does not define a `@fragment` entry point")?;

    if vertex_entry.is_none() {
        if wgsl.contains("fn vs_main") {
            wgsl = format!("{FULLSCREEN_VC_VS_MAIN}\n{wgsl}");
            vertex_entry = Some("vc_vs_main".to_string());
        } else {
            wgsl = format!("{FULLSCREEN_VS_MAIN}\n{wgsl}");
            vertex_entry = Some("vs_main".to_string());
        }
    }

    let final_mod = naga::front::wgsl::parse_str(&wgsl)
        .map_err(|e| anyhow!("WGSL parse error after vertex prepend:\n{}", e.emit_to_string(&wgsl)))?;
    let mut validator = naga::valid::Validator::new(
        naga::valid::ValidationFlags::all(),
        naga::valid::Capabilities::empty(),
    );
    validator
        .validate(&final_mod)
        .map_err(|e| anyhow!("WGSL validation error:\n{}", e.emit_to_string(&wgsl)))?;

    let uses_channels = final_mod.global_variables.iter().any(|(_, gv)| {
        matches!(
            final_mod.types[gv.ty].inner,
            naga::TypeInner::Image { .. }
        )
    });

    Ok(CompiledShaderProgram {
        wgsl,
        dialect: ShaderDialect::Wgsl,
        uniforms: Vec::new(),
        uses_channels,
        vertex_entry: vertex_entry.unwrap_or_else(|| "vs_main".to_string()),
        fragment_entry,
    })
}

/// Slot allocator packing reflected custom uniforms into `custom[0..16]` (`vec4<f32>`).
struct CustomSlotAllocator {
    slot: usize,
    comp: usize,
}

impl CustomSlotAllocator {
    fn new() -> Self {
        Self { slot: 0, comp: 0 }
    }

    fn alloc(&mut self, ty: ReflectedUniformType) -> Result<(usize, usize)> {
        let width = match ty {
            ReflectedUniformType::Float
            | ReflectedUniformType::Int
            | ReflectedUniformType::Bool => 1,
            ReflectedUniformType::Vec2 => 2,
            ReflectedUniformType::Vec3 => 3,
            ReflectedUniformType::Vec4 => 4,
        };
        if width == 3 || width == 4 {
            if self.comp > 0 {
                self.slot += 1;
                self.comp = 0;
            }
        } else if width == 2 {
            if self.comp == 1 {
                self.comp = 2;
            } else if self.comp > 2 {
                self.slot += 1;
                self.comp = 0;
            }
        } else if self.comp >= 4 {
            self.slot += 1;
            self.comp = 0;
        }
        if self.slot >= MAX_CUSTOM_UNIFORM_SLOTS {
            bail!(
                "Shader exceeds maximum {MAX_CUSTOM_UNIFORM_SLOTS} vec4 custom uniform slots (64 floats)"
            );
        }
        let out = (self.slot, self.comp);
        self.comp += width;
        if self.comp >= 4 {
            self.slot += 1;
            self.comp = 0;
        }
        Ok(out)
    }
}

fn comp_char(c: usize) -> char {
    match c {
        0 => 'x',
        1 => 'y',
        2 => 'z',
        _ => 'w',
    }
}

#[derive(Debug, Clone)]
struct ParsedUniformDecl {
    gl_type: String,
    name: String,
    is_array: bool,
}

fn parse_uniform_statement(stmt: &str) -> Option<Vec<ParsedUniformDecl>> {
    // Strip trailing ';' and leading whitespace
    let mut s = stmt.trim().trim_end_matches(';').trim();
    if !s.starts_with("uniform") {
        return None;
    }
    let after = &s["uniform".len()..];
    if !after.starts_with(|c: char| c.is_ascii_whitespace()) {
        return None;
    }
    s = after.trim_start();

    // Skip optional precision qualifiers (highp / mediump / lowp)
    loop {
        if let Some(rest) = strip_keyword_prefix(s, "highp")
            .or_else(|| strip_keyword_prefix(s, "mediump"))
            .or_else(|| strip_keyword_prefix(s, "lowp"))
        {
            s = rest.trim_start();
        } else {
            break;
        }
    }

    // Read type identifier
    let ty_end = s
        .bytes()
        .position(|b| !is_ident_char(b))
        .unwrap_or(s.len());
    if ty_end == 0 {
        return None;
    }
    let gl_type = s[..ty_end].to_string();
    let rest = s[ty_end..].trim();
    if rest.is_empty() {
        return None;
    }

    // Parse comma-separated declarators: `a, b, c[4]`
    let mut out = Vec::new();
    for part in rest.split(',') {
        let p = part.trim();
        if p.is_empty() {
            continue;
        }
        // Strip optional `= ...` initializer if present
        let p = p.split('=').next().unwrap_or(p).trim();
        let (name_part, is_array) = if let Some(br) = p.find('[') {
            (&p[..br], true)
        } else {
            (p, false)
        };
        let name = name_part.trim();
        if !name.is_empty() && name.bytes().all(is_ident_char) {
            out.push(ParsedUniformDecl {
                gl_type: gl_type.clone(),
                name: name.to_string(),
                is_array,
            });
        }
    }

    if out.is_empty() { None } else { Some(out) }
}

fn strip_keyword_prefix<'a>(s: &'a str, kw: &str) -> Option<&'a str> {
    let rest = s.strip_prefix(kw)?;
    if rest.is_empty() || !is_ident_char(rest.as_bytes()[0]) {
        Some(rest)
    } else {
        None
    }
}

/// Skip whitespace and comments from `i` in `bytes`.
fn skip_ws_and_comments(bytes: &[u8], mut i: usize) -> usize {
    let len = bytes.len();
    while i < len {
        if bytes[i].is_ascii_whitespace() {
            i += 1;
        } else if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
        } else if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
        } else {
            break;
        }
    }
    i
}

/// Check if an identifier appears as a standalone token outside comments.
fn contains_ident(stripped: &str, target: &str) -> bool {
    let bytes = stripped.as_bytes();
    let tbytes = target.as_bytes();
    let tlen = tbytes.len();
    let len = bytes.len();
    let mut i = 0usize;
    while i + tlen <= len {
        if &bytes[i..i + tlen] == tbytes {
            let prev_ok = i == 0 || !is_ident_char(bytes[i - 1]);
            let next_ok = i + tlen == len || !is_ident_char(bytes[i + tlen]);
            if prev_ok && next_ok {
                return true;
            }
        }
        i += 1;
    }
    false
}

/// Split top-level comma-separated argument strings inside `(...)`.
fn split_call_args(args_str: &str) -> Vec<String> {
    let bytes = args_str.as_bytes();
    let len = bytes.len();
    let mut args = Vec::new();
    let mut start = 0usize;
    let mut depth_p = 0i32;
    let mut depth_b = 0i32;
    let mut depth_c = 0i32;
    let mut i = 0usize;
    while i < len {
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            continue;
        }
        match bytes[i] {
            b'(' => depth_p += 1,
            b')' => depth_p -= 1,
            b'[' => depth_b += 1,
            b']' => depth_b -= 1,
            b'{' => depth_c += 1,
            b'}' => depth_c -= 1,
            b',' if depth_p == 0 && depth_b == 0 && depth_c == 0 => {
                args.push(args_str[start..i].to_string());
                start = i + 1;
            }
            _ => {}
        }
        i += 1;
    }
    if start <= len {
        let tail = args_str[start..].to_string();
        if !tail.trim().is_empty() || !args.is_empty() {
            args.push(tail);
        }
    }
    args
}

/// Rewrite GLSL ES 3.00 texture sampling calls (`texture`, `textureLod`, `textureGrad`, `textureProj`)
/// to Vulkan GLSL 450 separated texture+sampler syntax (`sampler2D(<tex>, vc_smp)`).
/// Uses `textureLod(..., 0.0)` for 2-arg `texture(s, uv)` so calls inside non-uniform branches
/// always pass WGSL uniformity validation (our channel textures have 1 mip level).
fn rewrite_texture_calls(src: &str) -> String {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 256);
    let mut i = 0usize;
    let mut prev_ident = String::new();
    let mut prev_was_dot = false;

    while i < len {
        // Preserve comments verbatim
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            let start = i;
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            out.push_str(&src[start..i]);
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            let start = i;
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            out.push_str(&src[start..i]);
            continue;
        }
        // Preserve preprocessor lines verbatim
        if bytes[i] == b'#' {
            let line_start = out.is_empty() || out.ends_with('\n');
            if line_start {
                let start = i;
                while i < len {
                    if bytes[i] == b'\\' && i + 1 < len && bytes[i + 1] == b'\n' {
                        i += 2;
                    } else if bytes[i] == b'\n' {
                        i += 1;
                        break;
                    } else {
                        i += 1;
                    }
                }
                out.push_str(&src[start..i]);
                prev_ident.clear();
                prev_was_dot = false;
                continue;
            }
        }

        if is_ident_start(bytes[i]) {
            let id_start = i;
            i += 1;
            while i < len && is_ident_char(bytes[i]) {
                i += 1;
            }
            let ident = &src[id_start..i];
            let is_tex_fn = matches!(
                ident,
                "texture" | "textureLod" | "textureGrad" | "textureProj"
            );
            let is_decl_return_type = matches!(
                prev_ident.as_str(),
                "vec4" | "vec3" | "vec2" | "float" | "int" | "uint" | "void" | "ivec4" | "uvec4"
            );

            if is_tex_fn && !prev_was_dot && !is_decl_return_type {
                let paren_pos = skip_ws_and_comments(bytes, i);
                if paren_pos < len && bytes[paren_pos] == b'(' {
                    // Find matching ')'
                    let mut p = paren_pos + 1;
                    let mut depth = 1i32;
                    while p < len && depth > 0 {
                        if p + 1 < len && bytes[p] == b'/' && bytes[p + 1] == b'/' {
                            p += 2;
                            while p < len && bytes[p] != b'\n' {
                                p += 1;
                            }
                            continue;
                        }
                        if p + 1 < len && bytes[p] == b'/' && bytes[p + 1] == b'*' {
                            p += 2;
                            while p + 1 < len && !(bytes[p] == b'*' && bytes[p + 1] == b'/') {
                                p += 1;
                            }
                            p = (p + 2).min(len);
                            continue;
                        }
                        match bytes[p] {
                            b'(' => depth += 1,
                            b')' => depth -= 1,
                            _ => {}
                        }
                        p += 1;
                    }
                    if depth == 0 {
                        let inner = &src[paren_pos + 1..p - 1];
                        let args = split_call_args(inner);
                        if args.len() >= 2 {
                            let arg0_re = rewrite_texture_calls(&args[0]);
                            let arg0_trim = arg0_re.trim();
                            let wrapped_sampler = if arg0_trim.starts_with("sampler2D(") {
                                arg0_trim.to_string()
                            } else {
                                format!("sampler2D({arg0_trim}, vc_smp)")
                            };
                            let rest_re: Vec<String> = args[1..]
                                .iter()
                                .map(|a| rewrite_texture_calls(a))
                                .collect();

                            match ident {
                                "texture" if rest_re.len() == 1 => {
                                    out.push_str(&format!(
                                        "textureLod({wrapped_sampler}, {}, 0.0)",
                                        rest_re[0].trim()
                                    ));
                                }
                                "texture" if rest_re.len() == 2 => {
                                    out.push_str(&format!(
                                        "textureLod({wrapped_sampler}, {}, {})",
                                        rest_re[0].trim(),
                                        rest_re[1].trim()
                                    ));
                                }
                                _ => {
                                    out.push_str(&format!(
                                        "{ident}({wrapped_sampler}, {})",
                                        rest_re.join(", ")
                                    ));
                                }
                            }
                            i = p;
                            prev_ident.clear();
                            prev_was_dot = false;
                            continue;
                        }
                    }
                }
            }

            out.push_str(ident);
            prev_ident.clear();
            prev_ident.push_str(ident);
            prev_was_dot = false;
            continue;
        }

        let b = bytes[i];
        out.push(b as char);
        if b == b'.' {
            prev_was_dot = true;
            prev_ident.clear();
        } else if !b.is_ascii_whitespace() {
            prev_was_dot = false;
            prev_ident.clear();
        }
        i += 1;
    }

    out
}

/// Replace standalone identifiers outside comments (and optionally only when not followed by `(`).
fn rewrite_identifiers(
    src: &str,
    sampler_map: &HashMap<String, String>,
    rename_user_main: bool,
    polyfill_isnan: bool,
    polyfill_isinf: bool,
    polyfill_outer: bool,
) -> (String, bool) {
    let bytes = src.as_bytes();
    let len = bytes.len();
    let mut out = String::with_capacity(len + 128);
    let mut i = 0usize;
    let mut brace_depth = 0i32;
    let mut prev_ident = String::new();
    let mut prev_was_dot = false;
    let mut renamed_main = false;

    while i < len {
        // Comments verbatim
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            let start = i;
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            out.push_str(&src[start..i]);
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            let start = i;
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            out.push_str(&src[start..i]);
            continue;
        }

        // Preprocessor lines: still replace `gl_FragCoord` / sampler aliases inside `#define` bodies!
        if is_ident_start(bytes[i]) {
            let start = i;
            i += 1;
            while i < len && is_ident_char(bytes[i]) {
                i += 1;
            }
            let ident = &src[start..i];

            if !prev_was_dot {
                if matches!(ident, "highp" | "mediump" | "lowp") {
                    // Desktop Vulkan GLSL 450 ignores precision qualifiers; Naga rejects them in function parameter lists.
                    continue;
                }
                if ident == "gl_FragCoord" {
                    out.push_str("vc_frag_coord");
                    prev_ident = "vc_frag_coord".to_string();
                    prev_was_dot = false;
                    continue;
                }
                if let Some(mapped) = sampler_map.get(ident) {
                    out.push_str(mapped);
                    prev_ident = mapped.clone();
                    prev_was_dot = false;
                    continue;
                }
                if polyfill_isnan && ident == "isnan" {
                    let next = skip_ws_and_comments(bytes, i);
                    if next < len && bytes[next] == b'(' {
                        out.push_str("vc_isnan");
                        prev_ident = "vc_isnan".to_string();
                        prev_was_dot = false;
                        continue;
                    }
                }
                if polyfill_isinf && ident == "isinf" {
                    let next = skip_ws_and_comments(bytes, i);
                    if next < len && bytes[next] == b'(' {
                        out.push_str("vc_isinf");
                        prev_ident = "vc_isinf".to_string();
                        prev_was_dot = false;
                        continue;
                    }
                }
                if polyfill_outer && ident == "outerProduct" {
                    let next = skip_ws_and_comments(bytes, i);
                    if next < len && bytes[next] == b'(' {
                        out.push_str("vc_outerProduct");
                        prev_ident = "vc_outerProduct".to_string();
                        prev_was_dot = false;
                        continue;
                    }
                }
                if ident == "sampler2D" {
                    // Rewrite `sampler2D` type annotations (e.g. function parameters) to `texture2D`,
                    // while leaving `sampler2D(tex, smp)` constructor calls untouched!
                    let next = skip_ws_and_comments(bytes, i);
                    if next < len && bytes[next] != b'(' {
                        out.push_str("texture2D");
                        prev_ident = "texture2D".to_string();
                        prev_was_dot = false;
                        continue;
                    }
                }
                if rename_user_main && brace_depth == 0 && ident == "main" && prev_ident == "void" {
                    let next = skip_ws_and_comments(bytes, i);
                    if next < len && bytes[next] == b'(' {
                        out.push_str("vc_user_main");
                        renamed_main = true;
                        prev_ident = "vc_user_main".to_string();
                        prev_was_dot = false;
                        continue;
                    }
                }
            }

            out.push_str(ident);
            prev_ident.clear();
            prev_ident.push_str(ident);
            prev_was_dot = false;
            continue;
        }

        let b = bytes[i];
        match b {
            b'{' => brace_depth += 1,
            b'}' => brace_depth = (brace_depth - 1).max(0),
            _ => {}
        }
        out.push(b as char);
        if b == b'.' {
            prev_was_dot = true;
            prev_ident.clear();
        } else if !b.is_ascii_whitespace() {
            prev_was_dot = false;
            prev_ident.clear();
        }
        i += 1;
    }

    (out, renamed_main)
}

/// Check if a top-level statement is `out [highp|mediump|lowp] vec4 <ident>;` without `layout(...)`.
fn try_rewrite_top_level_out_vec4(stmt: &str) -> Option<(String, String)> {
    let trimmed = stmt.trim();
    if !trimmed.starts_with("out") {
        return None;
    }
    let after_out = strip_keyword_prefix(trimmed, "out")?.trim_start();
    let after_prec = strip_keyword_prefix(after_out, "highp")
        .or_else(|| strip_keyword_prefix(after_out, "mediump"))
        .or_else(|| strip_keyword_prefix(after_out, "lowp"))
        .unwrap_or(after_out)
        .trim_start();
    let after_vec4 = strip_keyword_prefix(after_prec, "vec4")?.trim_start();
    let name = after_vec4.trim_end_matches(';').trim();
    if !name.is_empty() && name.bytes().all(is_ident_char) {
        Some((
            format!("layout(location = 0) out vec4 {name};"),
            name.to_string(),
        ))
    } else {
        None
    }
}

/// Transpile GLSL ES 3.00 (`glsl-studies`), Shadertoy (`mainImage` / `iResolution`), or native WGSL
/// into validated WGSL with a fullscreen triangle `@vertex` entry point and reflected custom uniforms.
pub fn transpile_glsl_to_wgsl(source: &str, y_flip: bool) -> Result<CompiledShaderProgram> {
    if source.trim().is_empty() {
        bail!("Shader source is empty");
    }

    if looks_like_wgsl(source) {
        return compile_wgsl_passthrough(source);
    }

    let stripped_raw = strip_comments_preserve_newlines(source);
    let has_main_image = contains_ident(&stripped_raw, "mainImage");
    let has_shadertoy_builtins = has_main_image
        || contains_ident(&stripped_raw, "iResolution")
        || contains_ident(&stripped_raw, "iTime")
        || contains_ident(&stripped_raw, "st_FragColor");
    let dialect = if has_shadertoy_builtins {
        ShaderDialect::Shadertoy
    } else {
        ShaderDialect::GlslStudy
    };

    // Pass 1: Walk top-level statements & preprocessor directives:
    // - Strip `#version ...`
    // - Strip `precision ...;`
    // - Extract & rewrite top-level `uniform ...;` -> private globals + uniform init assignments + reflected metadata
    // - Rewrite top-level `out vec4 <name>;` -> `layout(location = 0) out vec4 <name>;`
    let bytes = source.as_bytes();
    let len = bytes.len();
    let mut body = String::with_capacity(len + 512);
    let mut i = 0usize;
    let mut brace_depth = 0i32;
    let mut paren_depth = 0i32;

    let mut declared_globals: HashSet<String> = HashSet::new();
    let mut init_stmts: Vec<String> = Vec::new();
    let mut reflected: Vec<ReflectedUniform> = Vec::new();
    let mut allocator = CustomSlotAllocator::new();
    let mut sampler_map: HashMap<String, String> = HashMap::new();
    let mut next_custom_channel: usize = 0;
    let mut has_frag_output = false;

    while i < len {
        // Comments verbatim
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'/' {
            let start = i;
            i += 2;
            while i < len && bytes[i] != b'\n' {
                i += 1;
            }
            body.push_str(&source[start..i]);
            continue;
        }
        if i + 1 < len && bytes[i] == b'/' && bytes[i + 1] == b'*' {
            let start = i;
            i += 2;
            while i + 1 < len && !(bytes[i] == b'*' && bytes[i + 1] == b'/') {
                i += 1;
            }
            i = (i + 2).min(len);
            body.push_str(&source[start..i]);
            continue;
        }

        // Preprocessor line at start of line
        if bytes[i] == b'#' && (body.is_empty() || body.ends_with('\n')) {
            let start = i;
            while i < len {
                if bytes[i] == b'\\' && i + 1 < len && bytes[i + 1] == b'\n' {
                    i += 2;
                } else if bytes[i] == b'\n' {
                    i += 1;
                    break;
                } else {
                    i += 1;
                }
            }
            let line = &source[start..i];
            let trimmed = line.trim_start();
            if trimmed.starts_with("#version") {
                // Replace `#version 300 es` with empty newline to preserve line numbers
                body.push('\n');
            } else {
                body.push_str(line);
            }
            continue;
        }

        // Check for top-level `precision`, `uniform`, or `out` declarations
        if brace_depth == 0 && paren_depth == 0 && is_ident_start(bytes[i]) {
            let id_start = i;
            let mut id_end = i + 1;
            while id_end < len && is_ident_char(bytes[id_end]) {
                id_end += 1;
            }
            let kw = &source[id_start..id_end];

            if kw == "precision" {
                // Consume through `;`
                let mut end = id_end;
                while end < len && bytes[end] != b';' {
                    if bytes[end] == b'\n' {
                        body.push('\n');
                    }
                    end += 1;
                }
                if end < len && bytes[end] == b';' {
                    end += 1;
                }
                i = end;
                continue;
            }

            if kw == "uniform" {
                let mut end = id_end;
                while end < len && bytes[end] != b';' && bytes[end] != b'{' {
                    end += 1;
                }
                if end < len && bytes[end] == b';' {
                    end += 1;
                    let stmt = &source[id_start..end];
                    if let Some(decls) = parse_uniform_statement(stmt) {
                        for d in decls {
                            register_uniform(
                                &d,
                                &mut body,
                                &mut declared_globals,
                                &mut init_stmts,
                                &mut reflected,
                                &mut allocator,
                                &mut sampler_map,
                                &mut next_custom_channel,
                            )?;
                        }
                        // Preserve newline count from original statement
                        for b in stmt.bytes() {
                            if b == b'\n' {
                                body.push('\n');
                            }
                        }
                        i = end;
                        continue;
                    }
                }
            }

            if kw == "out" {
                let mut end = id_end;
                while end < len && bytes[end] != b';' && bytes[end] != b'{' && bytes[end] != b'(' {
                    end += 1;
                }
                if end < len && bytes[end] == b';' {
                    end += 1;
                    let stmt = &source[id_start..end];
                    if let Some((rewritten, _out_name)) = try_rewrite_top_level_out_vec4(stmt) {
                        has_frag_output = true;
                        body.push_str(&rewritten);
                        i = end;
                        continue;
                    }
                }
            }

            if kw == "layout" {
                // Detect explicit `layout(location = 0) out vec4 ...;`
                let mut end = id_end;
                while end < len && bytes[end] != b';' && bytes[end] != b'{' {
                    end += 1;
                }
                if end < len && bytes[end] == b';' {
                    let stmt = &source[id_start..=end];
                    if contains_ident(stmt, "out") && contains_ident(stmt, "vec4") {
                        has_frag_output = true;
                    }
                }
            }
        }

        let b = bytes[i];
        match b {
            b'{' => brace_depth += 1,
            b'}' => brace_depth = (brace_depth - 1).max(0),
            b'(' => paren_depth += 1,
            b')' => paren_depth = (paren_depth - 1).max(0),
            _ => {}
        }
        body.push(b as char);
        i += 1;
    }

    // Ensure standard iChannel0..3 mappings exist if Shadertoy shader references them without explicit decl
    for ch in 0..4 {
        let ch_name = format!("iChannel{ch}");
        sampler_map
            .entry(ch_name)
            .or_insert_with(|| format!("vc_ch{ch}"));
    }

    // Detect if the transformed body actually uses any channel texture or polyfilled builtins
    let stripped_body = strip_comments_preserve_newlines(&body);
    let uses_channels = sampler_map.keys().any(|k| contains_ident(&stripped_body, k))
        || contains_ident(&stripped_body, "sampler2D");
    let uses_isnan = contains_ident(&stripped_body, "isnan");
    let uses_isinf = contains_ident(&stripped_body, "isinf");
    let uses_outer = contains_ident(&stripped_body, "outerProduct");

    // Auto-declare implicit built-ins referenced by bare Shadertoy / snippet shaders
    let mut implicit_decls = String::new();
    let mut ensure_implicit = |name: &str, decl_line: &str, init_line: &str| {
        if !declared_globals.contains(name) && contains_ident(&stripped_body, name) {
            declared_globals.insert(name.to_string());
            implicit_decls.push_str(decl_line);
            implicit_decls.push('\n');
            init_stmts.push(init_line.to_string());
        }
    };
    ensure_implicit("iResolution", "vec3 iResolution;", "iResolution = vec3(vc_u.res_time.xy, 1.0);");
    ensure_implicit("uResolution", "vec2 uResolution;", "uResolution = vc_u.res_time.xy;");
    ensure_implicit("iTime", "float iTime;", "iTime = vc_u.res_time.w;");
    ensure_implicit("uTime", "float uTime;", "uTime = vc_u.res_time.w;");
    ensure_implicit("iTimeDelta", "float iTimeDelta;", "iTimeDelta = vc_u.delta_fps_frame_flip.x;");
    ensure_implicit("iFrameRate", "float iFrameRate;", "iFrameRate = vc_u.delta_fps_frame_flip.y;");
    ensure_implicit("iFrame", "int iFrame;", "iFrame = int(vc_u.delta_fps_frame_flip.z);");
    ensure_implicit("iMouse", "vec4 iMouse;", "iMouse = vc_u.mouse;");
    ensure_implicit("iDate", "vec4 iDate;", "iDate = vc_u.date;");
    ensure_implicit(
        "iChannelTime",
        "float iChannelTime[4];",
        "iChannelTime[0] = vc_u.channel_time.x; iChannelTime[1] = vc_u.channel_time.y; iChannelTime[2] = vc_u.channel_time.z; iChannelTime[3] = vc_u.channel_time.w;",
    );
    ensure_implicit(
        "iChannelResolution",
        "vec3 iChannelResolution[4];",
        "iChannelResolution[0] = vc_u.channel_res[0].xyz; iChannelResolution[1] = vc_u.channel_res[1].xyz; iChannelResolution[2] = vc_u.channel_res[2].xyz; iChannelResolution[3] = vc_u.channel_res[3].xyz;",
    );

    // Pass 2: Identifier rewrites (`gl_FragCoord`, precision qualifiers, polyfills, sampler aliases, `void main`)
    let (body_id, has_user_main) = rewrite_identifiers(
        &body,
        &sampler_map,
        true,
        uses_isnan,
        uses_isinf,
        uses_outer,
    );

    // Pass 3: Split multi-declarator arrays (`T a[N], b[M];`), rewrite matrix column swizzle
    // writes (`M[i].xy = ...`), and normalize remaining GLSL ES 3.00 const/struct quirks
    let body_arrays = split_multi_array_declarations(&body_id);
    let body_mats = rewrite_matrix_column_swizzle_assign(&body_arrays);
    let body_norm = normalize_glsl_const_and_struct_quirks(&body_mats);

    // Pass 4: Rewrite `texture(...)` / `textureLod(...)` / `textureGrad(...)` / `textureProj(...)` calls
    let body_final = if uses_channels {
        rewrite_texture_calls(&body_norm)
    } else {
        body_norm
    };

    if !has_user_main && !has_main_image {
        bail!("GLSL shader has neither `void main()` nor `void mainImage(out vec4, in vec2)` entry point");
    }

    // Assemble complete Vulkan GLSL 450 fragment shader
    let mut glsl450 = String::with_capacity(body_final.len() + 1024);
    glsl450.push_str("#version 450 core\n");
    glsl450.push_str(
        "layout(set = 0, binding = 0) uniform VcShaderBuiltins {\n\
         \x20   vec4 res_time;\n\
         \x20   vec4 delta_fps_frame_flip;\n\
         \x20   vec4 mouse;\n\
         \x20   vec4 date;\n\
         \x20   vec4 channel_time;\n\
         \x20   vec4 channel_res[4];\n\
         \x20   vec4 custom[16];\n\
         } vc_u;\n",
    );
    if uses_channels {
        glsl450.push_str(
            "layout(set = 0, binding = 1) uniform texture2D vc_ch0;\n\
             layout(set = 0, binding = 2) uniform texture2D vc_ch1;\n\
             layout(set = 0, binding = 3) uniform texture2D vc_ch2;\n\
             layout(set = 0, binding = 4) uniform texture2D vc_ch3;\n\
             layout(set = 0, binding = 5) uniform sampler vc_smp;\n",
        );
    }
    glsl450.push_str("vec4 vc_frag_coord;\n");
    if !has_frag_output {
        glsl450.push_str("layout(location = 0) out vec4 vc_out_color;\n");
    }
    if uses_isnan {
        glsl450.push_str(VC_ISNAN_POLYFILL);
    }
    if uses_isinf {
        glsl450.push_str(VC_ISINF_POLYFILL);
    }
    if uses_outer {
        glsl450.push_str(VC_OUTER_PRODUCT_POLYFILL);
    }
    glsl450.push_str(&implicit_decls);
    glsl450.push_str(&body_final);
    glsl450.push_str("\nvoid main() {\n");
    if y_flip {
        glsl450.push_str(
            "    vc_frag_coord = vec4(gl_FragCoord.x, vc_u.res_time.y - gl_FragCoord.y, gl_FragCoord.z, gl_FragCoord.w);\n",
        );
    } else {
        glsl450.push_str("    vc_frag_coord = gl_FragCoord;\n");
    }
    for stmt in &init_stmts {
        glsl450.push_str("    ");
        glsl450.push_str(stmt);
        glsl450.push('\n');
    }
    if has_user_main {
        glsl450.push_str("    vc_user_main();\n");
    } else {
        glsl450.push_str("    mainImage(vc_out_color, vc_frag_coord.xy);\n");
        glsl450.push_str("    vc_out_color.a = 1.0;\n");
    }
    glsl450.push_str("}\n");

    // Parse Vulkan GLSL 450 -> Naga IR
    let mut frontend = naga::front::glsl::Frontend::default();
    let options = naga::front::glsl::Options::from(naga::ShaderStage::Fragment);
    let mut module = frontend.parse(&options, &glsl450).map_err(|errs| {
        anyhow!(
            "Naga GLSL parse failed ({} error(s)):\n{}",
            errs.errors.len(),
            errs.emit_to_string(&glsl450)
        )
    })?;

    // Topologically sort functions so GLSL forward declarations validate cleanly in Naga,
    // and spill vector-component `out`/`inout` pointer arguments so emitted WGSL never takes `&vec.x`
    topological_sort_functions(&mut module);
    spill_vector_component_call_args(&mut module);

    // Validate Naga IR (using standard capabilities matching wgpu)
    let mut validator = naga::valid::Validator::new(
        naga::valid::ValidationFlags::all(),
        naga::valid::Capabilities::empty(),
    );
    let info = validator
        .validate(&module)
        .map_err(|e| anyhow!("Naga IR validation failed:\n{}", e.emit_to_string(&glsl450)))?;

    let fragment_entry = module
        .entry_points
        .iter()
        .find(|ep| ep.stage == naga::ShaderStage::Fragment)
        .map(|ep| ep.name.clone())
        .unwrap_or_else(|| "main".to_string());

    // Emit WGSL
    let frag_wgsl = naga::back::wgsl::write_string(
        &module,
        &info,
        naga::back::wgsl::WriterFlags::empty(),
    )
    .map_err(|e| anyhow!("Naga WGSL emission failed: {e}"))?;

    let (vs_prefix, vertex_entry) = if frag_wgsl.contains("fn vs_main") {
        (FULLSCREEN_VC_VS_MAIN, "vc_vs_main".to_string())
    } else {
        (FULLSCREEN_VS_MAIN, "vs_main".to_string())
    };
    let wgsl = format!("{vs_prefix}\n{frag_wgsl}");

    Ok(CompiledShaderProgram {
        wgsl,
        dialect,
        uniforms: reflected,
        uses_channels,
        vertex_entry,
        fragment_entry,
    })
}

#[allow(clippy::too_many_arguments)]
fn register_uniform(
    decl: &ParsedUniformDecl,
    body_out: &mut String,
    declared_globals: &mut HashSet<String>,
    init_stmts: &mut Vec<String>,
    reflected: &mut Vec<ReflectedUniform>,
    allocator: &mut CustomSlotAllocator,
    sampler_map: &mut HashMap<String, String>,
    next_custom_channel: &mut usize,
) -> Result<()> {
    let name = decl.name.as_str();
    let ty = decl.gl_type.as_str();

    // Built-in sampler channels (`iChannel0..3`) or custom `sampler2D` uniforms (`uReceiver`, etc.)
    if ty == "sampler2D" {
        if let Some(rest) = name.strip_prefix("iChannel")
            && let Ok(ch_idx) = rest.parse::<usize>()
            && ch_idx < 4
        {
            sampler_map.insert(name.to_string(), format!("vc_ch{ch_idx}"));
            return Ok(());
        }
        let ch_idx = (*next_custom_channel).min(3);
        *next_custom_channel = (*next_custom_channel + 1).min(3);
        sampler_map.insert(name.to_string(), format!("vc_ch{ch_idx}"));
        return Ok(());
    }

    if !declared_globals.insert(name.to_string()) {
        return Ok(());
    }

    // Built-in Shadertoy / glsl-studies uniforms
    match name {
        "uResolution" => {
            if ty == "vec3" {
                body_out.push_str("vec3 uResolution;");
                init_stmts.push("uResolution = vec3(vc_u.res_time.xy, 1.0);".to_string());
            } else {
                body_out.push_str("vec2 uResolution;");
                init_stmts.push("uResolution = vc_u.res_time.xy;".to_string());
            }
            return Ok(());
        }
        "iResolution" => {
            if ty == "vec2" {
                body_out.push_str("vec2 iResolution;");
                init_stmts.push("iResolution = vc_u.res_time.xy;".to_string());
            } else {
                body_out.push_str("vec3 iResolution;");
                init_stmts.push("iResolution = vec3(vc_u.res_time.xy, 1.0);".to_string());
            }
            return Ok(());
        }
        "uTime" | "iTime" => {
            body_out.push_str(&format!("float {name};"));
            init_stmts.push(format!("{name} = vc_u.res_time.w;"));
            return Ok(());
        }
        "iTimeDelta" => {
            body_out.push_str("float iTimeDelta;");
            init_stmts.push("iTimeDelta = vc_u.delta_fps_frame_flip.x;".to_string());
            return Ok(());
        }
        "iFrameRate" => {
            body_out.push_str("float iFrameRate;");
            init_stmts.push("iFrameRate = vc_u.delta_fps_frame_flip.y;".to_string());
            return Ok(());
        }
        "iFrame" => {
            body_out.push_str("int iFrame;");
            init_stmts.push("iFrame = int(vc_u.delta_fps_frame_flip.z);".to_string());
            return Ok(());
        }
        "iMouse" => {
            body_out.push_str("vec4 iMouse;");
            init_stmts.push("iMouse = vc_u.mouse;".to_string());
            return Ok(());
        }
        "iDate" => {
            body_out.push_str("vec4 iDate;");
            init_stmts.push("iDate = vc_u.date;".to_string());
            return Ok(());
        }
        "iChannelTime" if decl.is_array => {
            body_out.push_str("float iChannelTime[4];");
            init_stmts.push(
                "iChannelTime[0] = vc_u.channel_time.x; iChannelTime[1] = vc_u.channel_time.y; iChannelTime[2] = vc_u.channel_time.z; iChannelTime[3] = vc_u.channel_time.w;".to_string(),
            );
            return Ok(());
        }
        "iChannelResolution" if decl.is_array => {
            body_out.push_str("vec3 iChannelResolution[4];");
            init_stmts.push(
                "iChannelResolution[0] = vc_u.channel_res[0].xyz; iChannelResolution[1] = vc_u.channel_res[1].xyz; iChannelResolution[2] = vc_u.channel_res[2].xyz; iChannelResolution[3] = vc_u.channel_res[3].xyz;".to_string(),
            );
            return Ok(());
        }
        _ => {}
    }

    // Custom reflected uniform!
    let rty = match ty {
        "float" => ReflectedUniformType::Float,
        "int" | "uint" => ReflectedUniformType::Int,
        "bool" => ReflectedUniformType::Bool,
        "vec2" | "ivec2" | "uvec2" => ReflectedUniformType::Vec2,
        "vec3" | "ivec3" | "uvec3" => ReflectedUniformType::Vec3,
        "vec4" | "ivec4" | "uvec4" => ReflectedUniformType::Vec4,
        other => bail!("Unsupported custom uniform type `{other}` for `{name}`"),
    };
    let (slot, comp) = allocator.alloc(rty)?;
    reflected.push(ReflectedUniform {
        name: name.to_string(),
        ty: rty,
        slot,
        component: comp,
        default_val: 0.0,
    });

    body_out.push_str(&format!("{ty} {name};"));
    let c = comp_char(comp);
    let init = match ty {
        "float" => format!("{name} = vc_u.custom[{slot}].{c};"),
        "int" => format!("{name} = int(round(vc_u.custom[{slot}].{c}));"),
        "uint" => format!("{name} = uint(max(round(vc_u.custom[{slot}].{c}), 0.0));"),
        "bool" => format!("{name} = (vc_u.custom[{slot}].{c} > 0.5);"),
        "vec2" => {
            let swiz = if comp == 0 { "xy" } else { "zw" };
            format!("{name} = vc_u.custom[{slot}].{swiz};")
        }
        "ivec2" => {
            let swiz = if comp == 0 { "xy" } else { "zw" };
            format!("{name} = ivec2(round(vc_u.custom[{slot}].{swiz}));")
        }
        "uvec2" => {
            let swiz = if comp == 0 { "xy" } else { "zw" };
            format!("{name} = uvec2(max(round(vc_u.custom[{slot}].{swiz}), vec2(0.0)));")
        }
        "vec3" => format!("{name} = vc_u.custom[{slot}].xyz;"),
        "ivec3" => format!("{name} = ivec3(round(vc_u.custom[{slot}].xyz));"),
        "uvec3" => format!("{name} = uvec3(max(round(vc_u.custom[{slot}].xyz), vec3(0.0)));"),
        "vec4" => format!("{name} = vc_u.custom[{slot}];"),
        "ivec4" => format!("{name} = ivec4(round(vc_u.custom[{slot}]));"),
        "uvec4" => format!("{name} = uvec4(max(round(vc_u.custom[{slot}]), vec4(0.0)));"),
        _ => unreachable!(),
    };
    init_stmts.push(init);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn transpile_glsl_study_dialect_reflects_uniforms_and_y_flip() {
        let src = r#"#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
uniform bool uReference;
out vec4 fragColor;
void main() {
    vec2 uv = gl_FragCoord.xy / max(uResolution, vec2(1.0));
    float v = sin(uTime + uv.x * 6.28) * 0.5 + 0.5;
    if (uLightMode == 1) v *= 0.5;
    if (uCamMode == 1) v += 0.25;
    if (uReference) v = 1.0 - v;
    fragColor = vec4(uv.x, uv.y, v * (0.2 + uOpen), 1.0);
}
"#;
        let compiled_flip = transpile_glsl_to_wgsl(src, true).expect("compile glsl_study y_flip=true");
        assert_eq!(compiled_flip.dialect, ShaderDialect::GlslStudy);
        assert!(!compiled_flip.uses_channels);
        assert_eq!(compiled_flip.uniforms.len(), 4);
        assert_eq!(compiled_flip.uniforms[0].name, "uOpen");
        assert_eq!(compiled_flip.uniforms[0].ty, ReflectedUniformType::Float);
        assert_eq!(compiled_flip.uniforms[1].name, "uLightMode");
        assert_eq!(compiled_flip.uniforms[1].ty, ReflectedUniformType::Int);
        assert_eq!(compiled_flip.uniforms[2].name, "uCamMode");
        assert_eq!(compiled_flip.uniforms[3].name, "uReference");
        assert_eq!(compiled_flip.uniforms[3].ty, ReflectedUniformType::Bool);
        assert!(compiled_flip.wgsl.contains("@vertex"));
        assert!(compiled_flip.wgsl.contains("@fragment"));
        assert!(compiled_flip.wgsl.contains("res_time.y -"));

        let compiled_no_flip =
            transpile_glsl_to_wgsl(src, false).expect("compile glsl_study y_flip=false");
        assert!(!compiled_no_flip.wgsl.contains("res_time.y -"));

        // Verify WGSL parses back cleanly via Naga WGSL frontend!
        let parsed = naga::front::wgsl::parse_str(&compiled_flip.wgsl).expect("WGSL roundtrip parse");
        let mut validator = naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::empty(),
        );
        validator.validate(&parsed).expect("WGSL roundtrip validate");
    }

    #[test]
    fn transpile_shadertoy_main_image_and_channels() {
        let src = r#"
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec3 tex = texture(iChannel0, uv).rgb;
    vec3 col = 0.5 + 0.5 * cos(iTime + uv.xyx + vec3(0.0, 2.0, 4.0));
    fragColor = vec4(mix(col, tex, 0.25), 1.0);
}
"#;
        let compiled = transpile_glsl_to_wgsl(src, true).expect("compile bare Shadertoy");
        assert_eq!(compiled.dialect, ShaderDialect::Shadertoy);
        assert!(compiled.uses_channels);
        assert!(compiled.wgsl.contains("textureSampleLevel"));
        assert!(compiled.wgsl.contains("@vertex"));
        assert!(compiled.wgsl.contains("@fragment"));

        let parsed = naga::front::wgsl::parse_str(&compiled.wgsl).expect("WGSL roundtrip parse");
        let mut validator = naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::empty(),
        );
        validator.validate(&parsed).expect("WGSL roundtrip validate");
    }

    #[test]
    fn transpile_native_wgsl_passthrough() {
        let wgsl_in = r#"
@fragment
fn fs_main(@builtin(position) pos: vec4<f32>) -> @location(0) vec4<f32> {
    return vec4<f32>(fract(pos.x * 0.01), fract(pos.y * 0.01), 0.5, 1.0);
}
"#;
        let compiled = transpile_glsl_to_wgsl(wgsl_in, true).expect("WGSL passthrough");
        assert_eq!(compiled.dialect, ShaderDialect::Wgsl);
        assert_eq!(compiled.vertex_entry, "vs_main");
        assert_eq!(compiled.fragment_entry, "fs_main");
        assert!(compiled.wgsl.contains("fn vs_main"));
        assert!(compiled.wgsl.contains("fn fs_main"));
    }

    #[test]
    fn resolve_shader_source_fail_closed_trust_gate_and_inline_and_asset() {
        let mut embedded = BTreeMap::new();
        embedded.insert(
            "demo.glsl".to_string(),
            b"void mainImage(out vec4 c, in vec2 f) { c = vec4(1.0); }".to_vec(),
        );
        let untrusted = AssetLibrary::new(embedded, None, false);

        // 1. Inline always succeeds
        let cfg_inline = ShaderLayerConfig {
            inline: Some("void mainImage(out vec4 c, in vec2 f) { c = vec4(1.0); }".to_string()),
            ..Default::default()
        };
        assert!(resolve_shader_source(&cfg_inline, &untrusted).is_ok());

        // 2. Embedded asset:// always succeeds
        let cfg_asset = ShaderLayerConfig {
            src: "asset://demo.glsl".to_string(),
            ..Default::default()
        };
        assert!(resolve_shader_source(&cfg_asset, &untrusted).is_ok());

        // 3. External local path fails closed
        let cfg_local = ShaderLayerConfig {
            src: "/etc/passwd".to_string(),
            ..Default::default()
        };
        assert!(resolve_shader_source(&cfg_local, &untrusted).is_err());

        // 4. External gallery shader:// fails closed under untrusted Cowrie policy
        let cfg_gallery = ShaderLayerConfig {
            src: "shader://mechanical/02_involute_gear_pair".to_string(),
            ..Default::default()
        };
        assert!(resolve_shader_source(&cfg_gallery, &untrusted).is_err());

        // 5. Path traversal rejected even when trusted
        let trusted = AssetLibrary::default();
        let cfg_trav = ShaderLayerConfig {
            src: "shader://../Cargo.toml".to_string(),
            ..Default::default()
        };
        assert!(resolve_shader_source(&cfg_trav, &trusted).is_err());
    }

    #[test]
    fn eval_shader_uniforms_packs_scalars_and_vectors() {
        let src = r#"#version 300 es
precision highp float;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode;
uniform vec3 uEye;
out vec4 fragColor;
void main() {
    fragColor = vec4(uOpen, float(uLightMode), uEye.x + uEye.y + uEye.z, 1.0);
}
"#;
        let prog = transpile_glsl_to_wgsl(src, true).unwrap();
        let mut uniforms = BTreeMap::new();
        uniforms.insert("uOpen".to_string(), AnimValue::Constant(0.75));
        uniforms.insert("uLightMode".to_string(), AnimValue::Constant(2.0));
        uniforms.insert("uEye.x".to_string(), AnimValue::Constant(1.5));
        uniforms.insert("uEye.y".to_string(), AnimValue::Constant(-2.0));
        uniforms.insert("uEye.z".to_string(), AnimValue::Constant(3.25));
        let cfg = ShaderLayerConfig {
            uniforms,
            time_offset: 0.5,
            speed: AnimValue::Constant(2.0),
            ..Default::default()
        };
        let ubo = eval_shader_uniforms(&cfg, &prog, 1280, 720, 30, 30.0, None, [(1, 1); 4]);
        assert!((ubo.res_time[0] - 1280.0).abs() < 1e-4);
        assert!((ubo.res_time[1] - 720.0).abs() < 1e-4);
        assert!((ubo.res_time[3] - 2.5).abs() < 1e-4); // 1.0 * 2.0 + 0.5
        assert!((ubo.custom[0][0] - 0.75).abs() < 1e-4);
        assert!((ubo.custom[0][1] - 2.0).abs() < 1e-4);
        assert!((ubo.custom[1][0] - 1.5).abs() < 1e-4);
        assert!((ubo.custom[1][1] - (-2.0)).abs() < 1e-4);
        assert!((ubo.custom[1][2] - 3.25).abs() < 1e-4);
    }

    #[test]
    fn transpile_handles_forward_decls_polyfills_multi_arrays_mat_swizzle_and_out_comp() {
        let src = r#"#version 300 es
precision highp float;
precision mediump sampler3D;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float mapForward(vec3 p);

void writeComp(vec2 uv, out float yOut) {
    yOut = clamp(uv.x + uv.y, 0.0, 1.0);
}

float useForward(vec3 p, highp uint seed) {
    float a[4], b[4];
    a[0] = float(seed & 7u) * 0.1;
    b[0] = mapForward(p);
    mat3 m = mat3(1.0);
    m[0].xy = vec2(0.8, 0.6);
    mat2 op = outerProduct(vec2(1.0, 2.0), vec2(0.5, 0.25));
    float v = a[0] + b[0] + m[0].x + op[0][0];
    return isnan(v) ? 0.0 : v;
}

float mapForward(vec3 p) {
    return length(p) - 0.5;
}

void main() {
    vec2 uv = gl_FragCoord.xy / max(uResolution, vec2(1.0));
    vec3 col = vec3(uv.x, 0.0, 0.5);
    writeComp(uv, col.y);
    float f = useForward(vec3(uv, sin(uTime)), 3u);
    fragColor = vec4(col * clamp(f, 0.2, 1.0), 1.0);
}
"#;
        let compiled = transpile_glsl_to_wgsl(src, true).expect("compile tricky GLSL ES 3.00");
        assert_eq!(compiled.dialect, ShaderDialect::GlslStudy);
        let parsed = naga::front::wgsl::parse_str(&compiled.wgsl).expect("WGSL roundtrip parse");
        let mut validator = naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::empty(),
        );
        validator.validate(&parsed).expect("WGSL roundtrip validate");
    }

    #[test]
    fn scene_ir_with_shader_deserializes_cleanly() {
        let json = r#"{
            "version": 1,
            "canvas": { "width": 1280, "height": 720, "fps": 30, "duration_frames": 90 },
            "shader": {
                "src": "shader://mechanical/02_involute_gear_pair",
                "time_offset": 1.2,
                "speed": 1.0,
                "opacity": 0.95,
                "blend_mode": "replace",
                "uniforms": { "uLightMode": 0, "uOpen": 0.5 },
                "y_flip": true
            }
        }"#;
        let ir: crate::ir::SceneIr = serde_json::from_str(json).expect("deserialize SceneIr with shader");
        let sh = ir.shader.expect("shader field present");
        assert_eq!(sh.src, "shader://mechanical/02_involute_gear_pair");
        assert_eq!(sh.blend_mode, ShaderBlendMode::Replace);
        assert!(sh.y_flip);
        assert_eq!(sh.uniforms.len(), 2);
    }

    #[test]
    #[ignore = "live RTX 3090 headless Vulkan GPU render test (run under dual GPU locks)"]
    fn live_rtx3090_render_gallery_shaders() {
        use crate::grade::CinemaGradeConfig;
        use crate::ir::SceneIr;
        use crate::{RenderConfig, render_scene, render_shader_still_png};
        use crate::output::VideoEncoder;
        use vello::AaConfig;

        let out_dir = PathBuf::from("/var/tmp/vc-shader-verify");
        std::fs::create_dir_all(&out_dir).expect("create verify out dir");
        let mut assets = AssetLibrary::default();

        // 1. Live render `mechanical/02_involute_gear_pair` at t=1.2s (reference pose!)
        let gear_cfg = ShaderLayerConfig {
            src: "shader://mechanical/02_involute_gear_pair".to_string(),
            ..Default::default()
        };
        let gear_png = out_dir.join("01_involute_gear_pair.png");
        let gear_rep = render_shader_still_png(
            &gear_cfg,
            960,
            720,
            1.2,
            None,
            &mut assets,
            &gear_png,
        )
        .expect("render involute gear pair on RTX 3090");
        println!(
            "RECEIPT [gear_pair] adapter={} backend={} dialect={:?} compile_ms={:.1} render_ms={:.1} total_ms={:.1} out={}",
            gear_rep.adapter_name,
            gear_rep.adapter_backend,
            gear_rep.dialect,
            gear_rep.compile_ms,
            gear_rep.render_ms,
            gear_rep.total_ms,
            gear_rep.out_png.display()
        );
        let gear_img = image::open(&gear_png).expect("open gear png").to_rgba8();
        assert_eq!(gear_img.dimensions(), (960, 720));
        let gear_luma_sum: u64 = gear_img
            .pixels()
            .map(|p| (p[0] as u64 + p[1] as u64 + p[2] as u64) / 3)
            .sum();
        let gear_mean = gear_luma_sum as f64 / (960.0 * 720.0);
        println!("  gear_pair mean_luma={gear_mean:.2}");
        assert!(gear_mean > 12.0 && gear_mean < 245.0, "gear_pair unexpectedly blank/saturated: {gear_mean}");

        // 2. Live render `showcases/examples/example-alpine-valley` (Shadertoy + forward decls!)
        let alpine_cfg = ShaderLayerConfig {
            src: "shader://showcases/examples/example-alpine-valley".to_string(),
            ..Default::default()
        };
        let alpine_png = out_dir.join("02_alpine_valley.png");
        let alpine_rep = render_shader_still_png(
            &alpine_cfg,
            960,
            540,
            0.0,
            None,
            &mut assets,
            &alpine_png,
        )
        .expect("render alpine valley on RTX 3090");
        println!(
            "RECEIPT [alpine_valley] adapter={} backend={} dialect={:?} compile_ms={:.1} render_ms={:.1} total_ms={:.1} out={}",
            alpine_rep.adapter_name,
            alpine_rep.adapter_backend,
            alpine_rep.dialect,
            alpine_rep.compile_ms,
            alpine_rep.render_ms,
            alpine_rep.total_ms,
            alpine_rep.out_png.display()
        );
        let alpine_img = image::open(&alpine_png).expect("open alpine png").to_rgba8();
        assert_eq!(alpine_img.dimensions(), (960, 540));
        let alpine_luma_sum: u64 = alpine_img
            .pixels()
            .map(|p| (p[0] as u64 + p[1] as u64 + p[2] as u64) / 3)
            .sum();
        let alpine_mean = alpine_luma_sum as f64 / (960.0 * 540.0);
        // Verify Y-flip orientation: sky is at the TOP of the frame (brighter than shadowed valley bottom!)
        let top_row_luma: f64 = (0..960)
            .map(|x| {
                let p = alpine_img.get_pixel(x, 20);
                (p[0] as f64 + p[1] as f64 + p[2] as f64) / 3.0
            })
            .sum::<f64>()
            / 960.0;
        let bot_row_luma: f64 = (0..960)
            .map(|x| {
                let p = alpine_img.get_pixel(x, 520);
                (p[0] as f64 + p[1] as f64 + p[2] as f64) / 3.0
            })
            .sum::<f64>()
            / 960.0;
        println!(
            "  alpine_valley mean_luma={alpine_mean:.2} top_sky_luma={top_row_luma:.2} bottom_ground_luma={bot_row_luma:.2}"
        );
        assert!(alpine_mean > 15.0 && alpine_mean < 245.0, "alpine_valley blank: {alpine_mean}");
        assert!(
            top_row_luma > bot_row_luma,
            "alpine_valley Y-flip check failed (sky at top {top_row_luma:.1} should be brighter than valley floor {bot_row_luma:.1})"
        );

        // 3. Live render `mechanical/02_involute_gear_pair` + Vizvim Kodak 500T film grade!
        let kodak = CinemaGradeConfig {
            look: Some("kodak_500t".to_string()),
            ..Default::default()
        };
        let gear_kodak_png = out_dir.join("03_gear_pair_kodak500t.png");
        let gear_kodak_rep = render_shader_still_png(
            &gear_cfg,
            960,
            720,
            1.2,
            Some(&kodak),
            &mut assets,
            &gear_kodak_png,
        )
        .expect("render gear pair + kodak_500t on RTX 3090");
        println!(
            "RECEIPT [gear_pair_kodak500t] compile_ms={:.1} render_ms={:.1} total_ms={:.1} out={}",
            gear_kodak_rep.compile_ms,
            gear_kodak_rep.render_ms,
            gear_kodak_rep.total_ms,
            gear_kodak_rep.out_png.display()
        );

        // 4. Full SceneIr + Shader + Vizvim Grade + Vello 2D Typography overlay render_scene test!
        let scene_json = r##"{
            "version": 1,
            "canvas": { "width": 960, "height": 540, "fps": 30, "duration_frames": 2, "bg_color": "#090C12" },
            "shader": {
                "src": "shader://mechanical/02_involute_gear_pair",
                "time_offset": 1.2
            },
            "grade": { "look": "kodak_500t" },
            "nodes": [
                {
                    "type": "flex_box",
                    "style": { "width": 960, "height": 540, "padding": 36, "justify_content": "end" },
                    "children": [
                        {
                            "type": "text",
                            "text": "INVOLUTE GEAR PAIR · VULKAN NAGA",
                            "font_family": "sans",
                            "font_weight": "bold",
                            "font_size": 30,
                            "color": "#FFFFFF"
                        }
                    ]
                }
            ]
        }"##;
        let scene_ir: SceneIr = serde_json::from_str(scene_json).expect("parse shader SceneIr");
        let scene_dir = out_dir.join("scene_overlay");
        let rcfg = RenderConfig {
            out_mp4: None,
            png_dir: Some(scene_dir.clone()),
            png_frames: Some(vec![0, 1]),
            audio_path: None,
            cache_dir: None,
            encoder: VideoEncoder::Libx264,
            preset: "ultrafast".to_string(),
            cq: 23,
            aa_config: AaConfig::Area,
        };
        let scene_rep = render_scene(&scene_ir, &rcfg).expect("render shader + Vello overlay SceneIr");
        assert_eq!(scene_rep.pngs_written, 2);
        println!(
            "RECEIPT [scene_shader_vello_overlay] frames={} init_ms={:.1} render_ms={:.1} out={}",
            scene_rep.frames_rendered,
            scene_rep.init_time.as_secs_f64() * 1000.0,
            scene_rep.render_time.as_secs_f64() * 1000.0,
            scene_dir.join("frame_000.png").display()
        );
    }

    #[test]
    #[ignore = "exhaustive 1,001-shader corpus stress test (run with --ignored --nocapture)"]
    fn stress_test_1000_shader_corpus() {
        fn collect_glsl(dir: &Path, out: &mut Vec<PathBuf>) {
            let Ok(entries) = std::fs::read_dir(dir) else {
                return;
            };
            for ent in entries.flatten() {
                let p = ent.path();
                if p.is_dir() {
                    collect_glsl(&p, out);
                } else if p.extension().and_then(|e| e.to_str()) == Some("glsl") {
                    out.push(p);
                }
            }
        }

        let roots = [
            ("shaders/gallery", PathBuf::from("/home/omen/video-cortex/shaders/gallery")),
            ("upstream glsl-studies", PathBuf::from("/var/tmp/vc-upstream-inspect/glsl-studies")),
        ];

        for (label, root) in roots {
            if !root.is_dir() {
                println!("[skip] {label} not found at {}", root.display());
                continue;
            }
            let mut files = Vec::new();
            collect_glsl(&root, &mut files);
            files.sort();

            let mut runnable = 0usize;
            let mut passed_glsl = 0usize;
            let mut passed_wgsl_rt = 0usize;
            let mut failures: Vec<(String, String)> = Vec::new();

            for path in &files {
                let src = match std::fs::read_to_string(path) {
                    Ok(s) => s,
                    Err(_) => continue,
                };
                // Skip non-standalone library/helper files in upstream repo
                if label.starts_with("upstream")
                    && !src.contains("void main(")
                    && !src.contains("void main (")
                    && !src.contains("void mainImage(")
                {
                    continue;
                }
                if label.starts_with("upstream") && path.to_string_lossy().contains("receiver.frag.glsl") {
                    continue;
                }
                runnable += 1;
                let rel = path
                    .strip_prefix(&root)
                    .unwrap_or(path)
                    .display()
                    .to_string();

                match transpile_glsl_to_wgsl(&src, true) {
                    Ok(prog) => {
                        passed_glsl += 1;
                        match naga::front::wgsl::parse_str(&prog.wgsl) {
                            Ok(wgsl_mod) => {
                                let mut validator = naga::valid::Validator::new(
                                    naga::valid::ValidationFlags::all(),
                                    naga::valid::Capabilities::empty(),
                                );
                                match validator.validate(&wgsl_mod) {
                                    Ok(_) => passed_wgsl_rt += 1,
                                    Err(e) => failures.push((
                                        rel,
                                        format!("WGSL-VALID: {}", e.as_inner()),
                                    )),
                                }
                            }
                            Err(e) => {
                                failures.push((rel, format!("WGSL-PARSE: {}", e.message())));
                            }
                        }
                    }
                    Err(e) => {
                        let first_lines: String = e
                            .to_string()
                            .lines()
                            .take(10)
                            .collect::<Vec<_>>()
                            .join(" | ");
                        failures.push((rel, first_lines));
                    }
                }
            }

            let pct = if runnable > 0 {
                (passed_wgsl_rt as f64 / runnable as f64) * 100.0
            } else {
                0.0
            };
            println!(
                "=== CORPUS [{label}] runnable={runnable} glsl_ok={passed_glsl} wgsl_roundtrip_ok={passed_wgsl_rt} ({pct:.2}%) failures={} ===",
                failures.len()
            );
            for (idx, (rel, err)) in failures.iter().take(60).enumerate() {
                println!("  FAIL #{:02} {rel}: {err}", idx + 1);
            }
        }
    }
}
