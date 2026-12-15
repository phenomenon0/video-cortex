//! Headless `wgpu` 3D PBR + 2.5D Archival Cutout + Optical Post-FX GPU Pipeline.
//! Shares the exact `wgpu::Device` & `wgpu::Queue` owned by `HeadlessGpu` so 3D PBR
//! meshes, Z-depth cutouts, Vello 2D overlays, DoF rack focus, 3D motion blur, bloom,
//! ACES tone-mapping, and 35mm film grain run in one headless Vulkan pass.

use crate::anim::eval_anim;
use crate::assets::{AssetLibrary, DecodedHdrImage, DecodedImage};
use crate::cinema3d::{
    CinemaConfig, CinemaObjectKind, GlbScene, Mat4, MeshData, Vec3, Vertex3D, build_box_mesh,
    build_cylinder_mesh, build_gear_mesh, build_plane_mesh, build_slotted_disc_mesh,
    build_sparks_mesh, eval_camera, eval_color_rgb, eval_transform3d, parse_glb_scene,
};
use crate::grade::{CinemaGradeConfig, CubeLut3D, ResolvedGrade, resolve_grade};
use crate::shader_fx::{
    CompiledShaderProgram, ShaderLayerConfig, ShaderRenderReport, eval_shader_uniforms,
    resolve_shader_source, transpile_glsl_to_wgsl,
};
use crate::timeline::TransitionKind;
use crate::video_clip::is_video_uri;
use anyhow::{Context, Result, anyhow};
use bytemuck::{Pod, Zeroable};
use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;
use wgpu::util::DeviceExt;
use wgpu::{
    AddressMode, Backends, BindGroup, BindGroupDescriptor, BindGroupEntry, BindGroupLayout,
    BindGroupLayoutDescriptor, BindGroupLayoutEntry, BindingResource, BindingType, BlendComponent,
    BlendFactor, BlendOperation, BlendState, BufferBindingType, BufferDescriptor, BufferUsages,
    Color, ColorTargetState, ColorWrites, CommandEncoder, CommandEncoderDescriptor,
    CompareFunction, DepthBiasState, DepthStencilState, Device, DeviceDescriptor, ErrorFilter,
    Extent3d, FilterMode, FragmentState, FrontFace, IndexFormat, Instance, InstanceDescriptor,
    LoadOp, MapMode, Operations, Origin3d, PipelineCompilationOptions, PipelineLayout,
    PipelineLayoutDescriptor, PollType, PolygonMode, PowerPreference, PrimitiveState,
    PrimitiveTopology, Queue, RenderPassColorAttachment, RenderPassDepthStencilAttachment,
    RenderPassDescriptor, RenderPipeline, RenderPipelineDescriptor, RequestAdapterOptions, Sampler,
    SamplerBindingType, SamplerDescriptor, ShaderModuleDescriptor, ShaderSource, ShaderStages,
    StencilState, StoreOp, TexelCopyBufferInfo, TexelCopyBufferLayout, TexelCopyTextureInfo,
    Texture, TextureAspect, TextureDescriptor, TextureDimension, TextureFormat, TextureSampleType,
    TextureUsages, TextureView, TextureViewDescriptor, TextureViewDimension, VertexAttribute,
    VertexBufferLayout, VertexFormat, VertexState, VertexStepMode,
};

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
struct FrameUniforms {
    view: [[f32; 4]; 4],
    view_proj: [[f32; 4]; 4],
    prev_view_proj: [[f32; 4]; 4],
    light_view_proj: [[f32; 4]; 4],
    camera_pos: [f32; 4],
    ambient: [f32; 4],
    fog: [f32; 4],
    env_params: [f32; 4], // shadow_strength, ibl_strength, volumetric_strength, time_sec
    light_pos: [[f32; 4]; 4],
    light_col: [[f32; 4]; 4],
}

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
struct ObjectUniforms {
    model: [[f32; 4]; 4],
    prev_model: [[f32; 4]; 4],
    base_color: [f32; 4],
    emissive: [f32; 4],
    rim: [f32; 4],
    params: [f32; 4], // metallic, roughness, unlit, opacity
    extra: [f32; 4],  // has_normal_map, has_mr_map, receive_shadow, normal_scale
}

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
struct PostFxUniforms {
    resolution: [f32; 4],
    dof_params: [f32; 4],
    motion_bloom: [f32; 4],
    grade: [f32; 4],
    lens: [f32; 4],
    clip_x: [f32; 4],
    modes: [u32; 4],
    film_a: [f32; 4],
    film_b: [f32; 4],
    film_c: [f32; 4],
    grade_extra: [f32; 4],
    cdl_lift: [f32; 4],
    cdl_gamma: [f32; 4],
    cdl_gain: [f32; 4],
    shadow_tint: [f32; 4],
    highlight_tint: [f32; 4],
    anamorphic_tint: [f32; 4],
    lut_domain_min: [f32; 4],
    lut_domain_max: [f32; 4],
}

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
struct HaloUniforms {
    params: [f32; 4],
}

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
struct TransitionUniforms {
    params: [f32; 4],
    extra: [u32; 4],
}

#[repr(C)]
#[derive(Debug, Clone, Copy, Pod, Zeroable)]
struct ShaderComposeUniforms {
    base_color_lin: [f32; 4],
    params: [f32; 4], // x = opacity, y = blend_mode_id, z = 0, w = 0
}

const SHADER_COMPOSE_WGSL: &str = r#"
struct ShaderComposeUniforms {
    base_color_lin: vec4<f32>,
    params: vec4<f32>,
};

@group(0) @binding(0) var<uniform> cu: ShaderComposeUniforms;
@group(0) @binding(1) var shader_tex: texture_2d<f32>;
@group(0) @binding(2) var linear_sampler: sampler;

struct VsOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

struct FragOut {
    @location(0) hdr_color: vec4<f32>,
    @location(1) aux: vec4<f32>,
};

@vertex
fn vs_main(@builtin(vertex_index) vid: u32) -> VsOut {
    var positions = array<vec2<f32>, 3>(
        vec2<f32>(-1.0, -1.0),
        vec2<f32>(3.0, -1.0),
        vec2<f32>(-1.0, 3.0),
    );
    var uvs = array<vec2<f32>, 3>(
        vec2<f32>(0.0, 1.0),
        vec2<f32>(2.0, 1.0),
        vec2<f32>(0.0, -1.0),
    );
    var out: VsOut;
    out.pos = vec4<f32>(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

fn srgb_to_lin(c: vec3<f32>) -> vec3<f32> {
    let cc = max(c, vec3<f32>(0.0));
    let lo = cc / 12.92;
    let hi = pow((cc + 0.055) / 1.055, vec3<f32>(2.4));
    return select(hi, lo, cc <= vec3<f32>(0.04045));
}

@fragment
fn fs_main(in: VsOut) -> FragOut {
    let raw = textureSample(shader_tex, linear_sampler, in.uv);
    let clamped = clamp(raw.rgb, vec3<f32>(0.0), vec3<f32>(16.0));
    let src_lin = srgb_to_lin(clamped);
    let base_lin = cu.base_color_lin.rgb;
    let opacity = clamp(cu.params.x, 0.0, 1.0);
    let mode = u32(cu.params.y + 0.5);

    var out_lin = mix(base_lin, src_lin, opacity);
    if (mode == 1u) {
        // Alpha
        let a = clamp(raw.a, 0.0, 1.0) * opacity;
        out_lin = mix(base_lin, src_lin, a);
    } else if (mode == 2u) {
        // Add
        out_lin = base_lin + src_lin * opacity;
    } else if (mode == 3u) {
        // Screen
        let b1 = clamp(base_lin, vec3<f32>(0.0), vec3<f32>(1.0));
        let s1 = clamp(src_lin, vec3<f32>(0.0), vec3<f32>(1.0));
        let scr = vec3<f32>(1.0) - (vec3<f32>(1.0) - b1) * (vec3<f32>(1.0) - s1);
        out_lin = mix(base_lin, scr, opacity);
    } else if (mode == 4u) {
        // Multiply
        out_lin = mix(base_lin, base_lin * src_lin, opacity);
    }

    var out: FragOut;
    out.hdr_color = vec4<f32>(max(out_lin, vec3<f32>(0.0)), 1.0);
    out.aux = vec4<f32>(80.0, 0.0, 0.0, 0.0);
    return out;
}
"#;

struct CachedShaderPipeline {
    program: CompiledShaderProgram,
    pipeline: RenderPipeline,
}

struct GpuLut3DEntry {
    _texture: Texture,
    view: TextureView,
    size: u32,
    domain_min: [f32; 3],
    domain_max: [f32; 3],
}

struct GpuTextureEntry {
    _texture: Texture,
    view: TextureView,
    width: u32,
    height: u32,
    has_alpha: bool,
    is_hdr_float: bool,
}

struct GpuVideoTextureEntry {
    texture: Texture,
    view: TextureView,
    width: u32,
    height: u32,
    has_alpha: bool,
    last_frame_idx: u64,
}

const PBR_MSAA_SAMPLES: u32 = 4;

struct GpuMeshBuffers {
    vbuf: Arc<wgpu::Buffer>,
    ibuf: Arc<wgpu::Buffer>,
    index_count: u32,
}

struct GpuGlbScene {
    scene: GlbScene,
    prim_buffers: Vec<GpuMeshBuffers>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum DrawBlendMode {
    Opaque,
    Alpha,
    Additive,
}

struct PreparedDraw {
    mesh: Option<MeshData>,
    cached_buffers: Option<GpuMeshBuffers>,
    uniforms: ObjectUniforms,
    texture_key: Option<String>,
    normal_key: Option<String>,
    mr_key: Option<String>,
    blend_mode: DrawBlendMode,
    casts_shadow: bool,
    depth_sort_key: f32,
    world_center: [f32; 3],
    world_radius: f32,
}

/// Render target destination for [`CinemaGpuPipeline::render_cinema_pass`].
pub enum CinemaRenderTarget<'a> {
    External(&'a TextureView),
    TransitionA,
    TransitionB,
}

/// Persistent GPU resources for the Cinema 3D PBR + Vizvim Film/Grade Post-FX + Transition pipeline.
pub struct CinemaGpuPipeline {
    width: u32,
    height: u32,
    shadow_pipeline: RenderPipeline,
    pbr_opaque_pipeline: RenderPipeline,
    pbr_alpha_pipeline: RenderPipeline,
    pbr_additive_pipeline: RenderPipeline,
    postfx_pipeline: RenderPipeline,
    halo_prepare_pipeline: RenderPipeline,
    halo_blur_pipeline: RenderPipeline,
    transition_pipeline: RenderPipeline,
    shader_compose_1x_pipeline: RenderPipeline,
    shader_compose_4x_pipeline: RenderPipeline,
    shadow_frame_bgl: BindGroupLayout,
    frame_bgl: BindGroupLayout,
    object_bgl: BindGroupLayout,
    postfx_bgl: BindGroupLayout,
    halo_bgl: BindGroupLayout,
    transition_bgl: BindGroupLayout,
    shader_bgl: BindGroupLayout,
    shader_pipeline_layout: PipelineLayout,
    shader_compose_bgl: BindGroupLayout,
    linear_sampler: Sampler,
    shadow_sampler: Sampler,
    white_tex: GpuTextureEntry,
    black_tex: GpuTextureEntry,
    flat_normal_tex: GpuTextureEntry,
    identity_lut: GpuLut3DEntry,
    _shadow_tex: Texture,
    shadow_view: TextureView,
    _shader_rt_tex: Texture,
    shader_rt_view: TextureView,
    _hdr_msaa_tex: Texture,
    hdr_msaa_view: TextureView,
    _aux_msaa_tex: Texture,
    aux_msaa_view: TextureView,
    _hdr_tex: Texture,
    hdr_view: TextureView,
    _aux_tex: Texture,
    aux_view: TextureView,
    _depth_tex: Texture,
    depth_view: TextureView,
    _vello_tex: Texture,
    vello_view: TextureView,
    _halo_prep_tex: Texture,
    halo_prep_view: TextureView,
    _halo_tmp_tex: Texture,
    halo_tmp_view: TextureView,
    _halo_near_tex: Texture,
    halo_near_view: TextureView,
    _halo_far_tex: Texture,
    halo_far_view: TextureView,
    _trans_a_tex: Texture,
    trans_a_view: TextureView,
    _trans_b_tex: Texture,
    trans_b_view: TextureView,
    texture_cache: HashMap<String, GpuTextureEntry>,
    video_texture_cache: HashMap<String, GpuVideoTextureEntry>,
    lut_cache: HashMap<String, GpuLut3DEntry>,
    glb_cache: HashMap<String, Arc<GpuGlbScene>>,
    shader_cache: HashMap<String, CachedShaderPipeline>,
}

impl CinemaGpuPipeline {
    pub fn new(device: &Device, queue: &Queue, width: u32, height: u32) -> Result<Self> {
        let linear_sampler = device.create_sampler(&SamplerDescriptor {
            label: Some("cinema-linear-sampler"),
            address_mode_u: AddressMode::Repeat,
            address_mode_v: AddressMode::Repeat,
            address_mode_w: AddressMode::Repeat,
            mag_filter: FilterMode::Linear,
            min_filter: FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            ..Default::default()
        });
        let shadow_sampler = device.create_sampler(&SamplerDescriptor {
            label: Some("cinema-shadow-sampler"),
            address_mode_u: AddressMode::ClampToEdge,
            address_mode_v: AddressMode::ClampToEdge,
            address_mode_w: AddressMode::ClampToEdge,
            mag_filter: FilterMode::Linear,
            min_filter: FilterMode::Linear,
            compare: Some(CompareFunction::LessEqual),
            ..Default::default()
        });

        let white_img = DecodedImage::from_rgba(1, 1, vec![255, 255, 255, 255])?;
        let white_tex = upload_rgba_texture(device, queue, "cinema-white-1x1", &white_img);
        let black_img = DecodedImage::from_rgba(1, 1, vec![0, 0, 0, 0])?;
        let black_tex = upload_rgba_texture(device, queue, "cinema-black-1x1", &black_img);
        let flat_n_img = DecodedImage::from_rgba(1, 1, vec![128, 128, 255, 255])?;
        let flat_normal_tex = upload_rgba_texture(device, queue, "cinema-flat-normal-1x1", &flat_n_img);

        let shadow_tex = device.create_texture(&TextureDescriptor {
            label: Some("cinema-shadow-map-2048"),
            size: Extent3d {
                width: 2048,
                height: 2048,
                depth_or_array_layers: 1,
            },
            mip_level_count: 1,
            sample_count: 1,
            dimension: TextureDimension::D2,
            format: TextureFormat::Depth32Float,
            usage: TextureUsages::RENDER_ATTACHMENT | TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
        });
        let shadow_view = shadow_tex.create_view(&TextureViewDescriptor::default());

        let make_rt = |label: &str, format: TextureFormat, extra: TextureUsages| -> (Texture, TextureView) {
            let tex = device.create_texture(&TextureDescriptor {
                label: Some(label),
                size: Extent3d {
                    width,
                    height,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: 1,
                dimension: TextureDimension::D2,
                format,
                usage: TextureUsages::RENDER_ATTACHMENT | TextureUsages::TEXTURE_BINDING | extra,
                view_formats: &[],
            });
            let view = tex.create_view(&TextureViewDescriptor::default());
            (tex, view)
        };

        let make_msaa_rt = |label: &str, format: TextureFormat| -> (Texture, TextureView) {
            let tex = device.create_texture(&TextureDescriptor {
                label: Some(label),
                size: Extent3d {
                    width,
                    height,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: PBR_MSAA_SAMPLES,
                dimension: TextureDimension::D2,
                format,
                usage: TextureUsages::RENDER_ATTACHMENT,
                view_formats: &[],
            });
            let view = tex.create_view(&TextureViewDescriptor::default());
            (tex, view)
        };

        let (hdr_msaa_tex, hdr_msaa_view) = make_msaa_rt("cinema-hdr-msaa4", TextureFormat::Rgba16Float);
        let (aux_msaa_tex, aux_msaa_view) = make_msaa_rt("cinema-aux-msaa4", TextureFormat::Rgba16Float);
        let (shader_rt_tex, shader_rt_view) =
            make_rt("cinema-shader-rt", TextureFormat::Rgba16Float, TextureUsages::empty());
        let (hdr_tex, hdr_view) = make_rt("cinema-hdr-rt", TextureFormat::Rgba16Float, TextureUsages::empty());
        let (aux_tex, aux_view) = make_rt("cinema-aux-rt", TextureFormat::Rgba16Float, TextureUsages::empty());
        let (depth_tex, depth_view) = make_msaa_rt("cinema-depth-msaa4", TextureFormat::Depth32Float);
        let (vello_tex, vello_view) = make_rt(
            "cinema-vello-overlay",
            TextureFormat::Rgba8Unorm,
            TextureUsages::STORAGE_BINDING | TextureUsages::COPY_SRC,
        );

        let qw = (width / 4).max(4);
        let qh = (height / 4).max(4);
        let make_q_rt = |label: &str| -> (Texture, TextureView) {
            let tex = device.create_texture(&TextureDescriptor {
                label: Some(label),
                size: Extent3d {
                    width: qw,
                    height: qh,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: 1,
                dimension: TextureDimension::D2,
                format: TextureFormat::Rgba16Float,
                usage: TextureUsages::RENDER_ATTACHMENT | TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
            });
            let view = tex.create_view(&TextureViewDescriptor::default());
            (tex, view)
        };
        let (halo_prep_tex, halo_prep_view) = make_q_rt("cinema-halo-prep");
        let (halo_tmp_tex, halo_tmp_view) = make_q_rt("cinema-halo-tmp");
        let (halo_near_tex, halo_near_view) = make_q_rt("cinema-halo-near");
        let (halo_far_tex, halo_far_view) = make_q_rt("cinema-halo-far");

        let (trans_a_tex, trans_a_view) = make_rt(
            "cinema-transition-a",
            TextureFormat::Rgba8Unorm,
            TextureUsages::STORAGE_BINDING | TextureUsages::COPY_SRC,
        );
        let (trans_b_tex, trans_b_view) = make_rt(
            "cinema-transition-b",
            TextureFormat::Rgba8Unorm,
            TextureUsages::STORAGE_BINDING | TextureUsages::COPY_SRC,
        );

        let identity_lut = upload_lut3d_texture(device, queue, "cinema-lut-identity", &CubeLut3D::identity_2());

        let shadow_frame_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-shadow-frame-bgl"),
            entries: &[BindGroupLayoutEntry {
                binding: 0,
                visibility: ShaderStages::VERTEX_FRAGMENT,
                ty: BindingType::Buffer {
                    ty: BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });

        let frame_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-frame-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::VERTEX_FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Depth,
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Comparison),
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 3,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 4,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });

        let object_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-object-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::VERTEX_FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 3,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 4,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
            ],
        });

        let shadow_shader = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-shadow-shader"),
            source: ShaderSource::Wgsl(include_str!("shaders/shadow.wgsl").into()),
        });
        let shadow_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-shadow-layout"),
            bind_group_layouts: &[Some(&shadow_frame_bgl), Some(&object_bgl)],
            immediate_size: 0,
        });

        let pbr_shader = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-pbr-shader"),
            source: ShaderSource::Wgsl(include_str!("shaders/pbr_mesh.wgsl").into()),
        });

        let pbr_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-pbr-layout"),
            bind_group_layouts: &[Some(&frame_bgl), Some(&object_bgl)],
            immediate_size: 0,
        });

        let vbuf_layout = VertexBufferLayout {
            array_stride: std::mem::size_of::<Vertex3D>() as u64,
            step_mode: VertexStepMode::Vertex,
            attributes: &[
                VertexAttribute {
                    offset: 0,
                    shader_location: 0,
                    format: VertexFormat::Float32x3,
                },
                VertexAttribute {
                    offset: 12,
                    shader_location: 1,
                    format: VertexFormat::Float32x3,
                },
                VertexAttribute {
                    offset: 24,
                    shader_location: 2,
                    format: VertexFormat::Float32x2,
                },
            ],
        };

        let make_pbr_pipeline = |label: &str, mode: DrawBlendMode| -> RenderPipeline {
            let color_blend = match mode {
                DrawBlendMode::Opaque => None,
                DrawBlendMode::Alpha => Some(BlendState {
                    color: BlendComponent {
                        src_factor: BlendFactor::SrcAlpha,
                        dst_factor: BlendFactor::OneMinusSrcAlpha,
                        operation: BlendOperation::Add,
                    },
                    alpha: BlendComponent {
                        src_factor: BlendFactor::One,
                        dst_factor: BlendFactor::OneMinusSrcAlpha,
                        operation: BlendOperation::Add,
                    },
                }),
                DrawBlendMode::Additive => Some(BlendState {
                    color: BlendComponent {
                        src_factor: BlendFactor::SrcAlpha,
                        dst_factor: BlendFactor::One,
                        operation: BlendOperation::Add,
                    },
                    alpha: BlendComponent {
                        src_factor: BlendFactor::Zero,
                        dst_factor: BlendFactor::One,
                        operation: BlendOperation::Add,
                    },
                }),
            };
            let aux_write_mask = if mode == DrawBlendMode::Additive {
                ColorWrites::empty()
            } else {
                ColorWrites::ALL
            };

            device.create_render_pipeline(&RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&pbr_layout),
                vertex: VertexState {
                    module: &pbr_shader,
                    entry_point: Some("vs_main"),
                    compilation_options: PipelineCompilationOptions::default(),
                    buffers: &[Some(vbuf_layout.clone())],
                },
                primitive: PrimitiveState {
                    topology: PrimitiveTopology::TriangleList,
                    strip_index_format: None,
                    front_face: FrontFace::Ccw,
                    cull_mode: None, // double-sided for archival cutouts & thin planes
                    unclipped_depth: false,
                    polygon_mode: PolygonMode::Fill,
                    conservative: false,
                },
                depth_stencil: Some(DepthStencilState {
                    format: TextureFormat::Depth32Float,
                    depth_write_enabled: Some(mode == DrawBlendMode::Opaque),
                    depth_compare: Some(CompareFunction::LessEqual),
                    stencil: StencilState::default(),
                    bias: DepthBiasState::default(),
                }),
                multisample: wgpu::MultisampleState {
                    count: PBR_MSAA_SAMPLES,
                    mask: !0,
                    alpha_to_coverage_enabled: false,
                },
                fragment: Some(FragmentState {
                    module: &pbr_shader,
                    entry_point: Some("fs_main"),
                    compilation_options: PipelineCompilationOptions::default(),
                    targets: &[
                        Some(ColorTargetState {
                            format: TextureFormat::Rgba16Float,
                            blend: color_blend,
                            write_mask: ColorWrites::ALL,
                        }),
                        Some(ColorTargetState {
                            format: TextureFormat::Rgba16Float,
                            blend: None,
                            write_mask: aux_write_mask,
                        }),
                    ],
                }),
                multiview_mask: None,
                cache: None,
            })
        };

        let shadow_pipeline = device.create_render_pipeline(&RenderPipelineDescriptor {
            label: Some("cinema-shadow-pipeline"),
            layout: Some(&shadow_layout),
            vertex: VertexState {
                module: &shadow_shader,
                entry_point: Some("vs_shadow"),
                compilation_options: PipelineCompilationOptions::default(),
                buffers: &[Some(vbuf_layout.clone())],
            },
            primitive: PrimitiveState {
                topology: PrimitiveTopology::TriangleList,
                strip_index_format: None,
                front_face: FrontFace::Ccw,
                cull_mode: None,
                unclipped_depth: false,
                polygon_mode: PolygonMode::Fill,
                conservative: false,
            },
            depth_stencil: Some(DepthStencilState {
                format: TextureFormat::Depth32Float,
                depth_write_enabled: Some(true),
                depth_compare: Some(CompareFunction::LessEqual),
                stencil: StencilState::default(),
                bias: DepthBiasState {
                    constant: 2,
                    slope_scale: 2.0,
                    clamp: 0.0,
                },
            }),
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(FragmentState {
                module: &shadow_shader,
                entry_point: Some("fs_shadow"),
                compilation_options: PipelineCompilationOptions::default(),
                targets: &[],
            }),
            multiview_mask: None,
            cache: None,
        });

        let pbr_opaque_pipeline = make_pbr_pipeline("cinema-pbr-opaque", DrawBlendMode::Opaque);
        let pbr_alpha_pipeline = make_pbr_pipeline("cinema-pbr-alpha", DrawBlendMode::Alpha);
        let pbr_additive_pipeline = make_pbr_pipeline("cinema-pbr-additive", DrawBlendMode::Additive);

        let postfx_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-postfx-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 3,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 4,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 5,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 6,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 7,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: false },
                        view_dimension: TextureViewDimension::D3,
                        multisampled: false,
                    },
                    count: None,
                },
            ],
        });

        let postfx_shader = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-postfx-shader"),
            source: ShaderSource::Wgsl(include_str!("shaders/postfx.wgsl").into()),
        });

        let postfx_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-postfx-layout"),
            bind_group_layouts: &[Some(&postfx_bgl)],
            immediate_size: 0,
        });

        let postfx_pipeline = device.create_render_pipeline(&RenderPipelineDescriptor {
            label: Some("cinema-postfx-pipeline"),
            layout: Some(&postfx_layout),
            vertex: VertexState {
                module: &postfx_shader,
                entry_point: Some("vs_main"),
                compilation_options: PipelineCompilationOptions::default(),
                buffers: &[],
            },
            primitive: PrimitiveState {
                topology: PrimitiveTopology::TriangleList,
                ..Default::default()
            },
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(FragmentState {
                module: &postfx_shader,
                entry_point: Some("fs_main"),
                compilation_options: PipelineCompilationOptions::default(),
                targets: &[Some(ColorTargetState {
                    format: TextureFormat::Rgba8Unorm,
                    blend: Some(BlendState {
                        color: BlendComponent {
                            src_factor: BlendFactor::SrcAlpha,
                            dst_factor: BlendFactor::OneMinusSrcAlpha,
                            operation: BlendOperation::Add,
                        },
                        alpha: BlendComponent {
                            src_factor: BlendFactor::One,
                            dst_factor: BlendFactor::OneMinusSrcAlpha,
                            operation: BlendOperation::Add,
                        },
                    }),
                    write_mask: ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });

        // Quarter-res Vizvim Halation Field pipelines
        let halo_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-halo-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        let halo_shader = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-halo-shader"),
            source: ShaderSource::Wgsl(include_str!("shaders/halation.wgsl").into()),
        });
        let halo_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-halo-layout"),
            bind_group_layouts: &[Some(&halo_bgl)],
            immediate_size: 0,
        });
        let make_halo_pipe = |label: &str, entry: &str| -> RenderPipeline {
            device.create_render_pipeline(&RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&halo_layout),
                vertex: VertexState {
                    module: &halo_shader,
                    entry_point: Some("vs_main"),
                    compilation_options: PipelineCompilationOptions::default(),
                    buffers: &[],
                },
                primitive: PrimitiveState {
                    topology: PrimitiveTopology::TriangleList,
                    ..Default::default()
                },
                depth_stencil: None,
                multisample: wgpu::MultisampleState::default(),
                fragment: Some(FragmentState {
                    module: &halo_shader,
                    entry_point: Some(entry),
                    compilation_options: PipelineCompilationOptions::default(),
                    targets: &[Some(ColorTargetState {
                        format: TextureFormat::Rgba16Float,
                        blend: None,
                        write_mask: ColorWrites::ALL,
                    })],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        let halo_prepare_pipeline = make_halo_pipe("cinema-halo-prepare", "fs_halo_prepare");
        let halo_blur_pipeline = make_halo_pipe("cinema-halo-blur", "fs_halo_blur");

        // GPU Dual-Frame Transition Engine pipeline
        let transition_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-transition-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 3,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        let transition_shader = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-transition-shader"),
            source: ShaderSource::Wgsl(include_str!("shaders/transition.wgsl").into()),
        });
        let transition_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-transition-layout"),
            bind_group_layouts: &[Some(&transition_bgl)],
            immediate_size: 0,
        });
        let transition_pipeline = device.create_render_pipeline(&RenderPipelineDescriptor {
            label: Some("cinema-transition-pipeline"),
            layout: Some(&transition_layout),
            vertex: VertexState {
                module: &transition_shader,
                entry_point: Some("vs_main"),
                compilation_options: PipelineCompilationOptions::default(),
                buffers: &[],
            },
            primitive: PrimitiveState {
                topology: PrimitiveTopology::TriangleList,
                ..Default::default()
            },
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(FragmentState {
                module: &transition_shader,
                entry_point: Some("fs_main"),
                compilation_options: PipelineCompilationOptions::default(),
                targets: &[Some(ColorTargetState {
                    format: TextureFormat::Rgba8Unorm,
                    blend: None,
                    write_mask: ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });

        // Procedural GLSL / Shadertoy / WGSL Shader Layer layout + HDR compose pipelines
        let shader_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-shader-fx-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 3,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 4,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 5,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        let shader_pipeline_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-shader-fx-layout"),
            bind_group_layouts: &[Some(&shader_bgl)],
            immediate_size: 0,
        });

        let shader_compose_bgl = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: Some("cinema-shader-compose-bgl"),
            entries: &[
                BindGroupLayoutEntry {
                    binding: 0,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Buffer {
                        ty: BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 1,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Texture {
                        sample_type: TextureSampleType::Float { filterable: true },
                        view_dimension: TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                BindGroupLayoutEntry {
                    binding: 2,
                    visibility: ShaderStages::FRAGMENT,
                    ty: BindingType::Sampler(SamplerBindingType::Filtering),
                    count: None,
                },
            ],
        });
        let shader_compose_shader = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-shader-compose-shader"),
            source: ShaderSource::Wgsl(SHADER_COMPOSE_WGSL.into()),
        });
        let shader_compose_layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: Some("cinema-shader-compose-layout"),
            bind_group_layouts: &[Some(&shader_compose_bgl)],
            immediate_size: 0,
        });
        let make_shader_compose_pipe = |label: &str, sample_count: u32| -> RenderPipeline {
            device.create_render_pipeline(&RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&shader_compose_layout),
                vertex: VertexState {
                    module: &shader_compose_shader,
                    entry_point: Some("vs_main"),
                    compilation_options: PipelineCompilationOptions::default(),
                    buffers: &[],
                },
                primitive: PrimitiveState {
                    topology: PrimitiveTopology::TriangleList,
                    ..Default::default()
                },
                depth_stencil: None,
                multisample: wgpu::MultisampleState {
                    count: sample_count,
                    mask: !0,
                    alpha_to_coverage_enabled: false,
                },
                fragment: Some(FragmentState {
                    module: &shader_compose_shader,
                    entry_point: Some("fs_main"),
                    compilation_options: PipelineCompilationOptions::default(),
                    targets: &[
                        Some(ColorTargetState {
                            format: TextureFormat::Rgba16Float,
                            blend: None,
                            write_mask: ColorWrites::ALL,
                        }),
                        Some(ColorTargetState {
                            format: TextureFormat::Rgba16Float,
                            blend: None,
                            write_mask: ColorWrites::ALL,
                        }),
                    ],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        let shader_compose_1x_pipeline = make_shader_compose_pipe("cinema-shader-compose-1x", 1);
        let shader_compose_4x_pipeline =
            make_shader_compose_pipe("cinema-shader-compose-4x", PBR_MSAA_SAMPLES);

        Ok(Self {
            width,
            height,
            shadow_pipeline,
            pbr_opaque_pipeline,
            pbr_alpha_pipeline,
            pbr_additive_pipeline,
            postfx_pipeline,
            halo_prepare_pipeline,
            halo_blur_pipeline,
            transition_pipeline,
            shader_compose_1x_pipeline,
            shader_compose_4x_pipeline,
            shadow_frame_bgl,
            frame_bgl,
            object_bgl,
            postfx_bgl,
            halo_bgl,
            transition_bgl,
            shader_bgl,
            shader_pipeline_layout,
            shader_compose_bgl,
            linear_sampler,
            shadow_sampler,
            white_tex,
            black_tex,
            flat_normal_tex,
            identity_lut,
            _shadow_tex: shadow_tex,
            shadow_view,
            _shader_rt_tex: shader_rt_tex,
            shader_rt_view,
            _hdr_msaa_tex: hdr_msaa_tex,
            hdr_msaa_view,
            _aux_msaa_tex: aux_msaa_tex,
            aux_msaa_view,
            _hdr_tex: hdr_tex,
            hdr_view,
            _aux_tex: aux_tex,
            aux_view,
            _depth_tex: depth_tex,
            depth_view,
            _vello_tex: vello_tex,
            vello_view,
            _halo_prep_tex: halo_prep_tex,
            halo_prep_view,
            _halo_tmp_tex: halo_tmp_tex,
            halo_tmp_view,
            _halo_near_tex: halo_near_tex,
            halo_near_view,
            _halo_far_tex: halo_far_tex,
            halo_far_view,
            _trans_a_tex: trans_a_tex,
            trans_a_view,
            _trans_b_tex: trans_b_tex,
            trans_b_view,
            texture_cache: HashMap::new(),
            video_texture_cache: HashMap::new(),
            lut_cache: HashMap::new(),
            glb_cache: HashMap::new(),
            shader_cache: HashMap::new(),
        })
    }

    pub fn vello_overlay_view(&self) -> &TextureView {
        &self.vello_view
    }

    pub fn trans_a_view(&self) -> &TextureView {
        &self.trans_a_view
    }

    pub fn trans_b_view(&self) -> &TextureView {
        &self.trans_b_view
    }

    fn ensure_lut3d(
        &mut self,
        device: &Device,
        queue: &Queue,
        assets: &AssetLibrary,
        src: &str,
    ) -> Result<()> {
        if self.lut_cache.contains_key(src) {
            return Ok(());
        }
        let bytes = assets
            .load_bytes(src)
            .with_context(|| format!("Failed loading .cube LUT `{src}`"))?;
        let text = std::str::from_utf8(&bytes)
            .with_context(|| format!("LUT `{src}` is not valid UTF-8 text"))?;
        let lut = CubeLut3D::parse_cube(text)
            .with_context(|| format!("Failed parsing .cube LUT `{src}`"))?;
        let entry = upload_lut3d_texture(device, queue, src, &lut);
        self.lut_cache.insert(src.to_string(), entry);
        Ok(())
    }

    fn encode_halation_field(
        &self,
        device: &Device,
        encoder: &mut CommandEncoder,
        has_3d: bool,
    ) {
        let src_view = if has_3d { &self.hdr_view } else { &self.vello_view };
        let run_pass = |enc: &mut CommandEncoder,
                        pipe: &RenderPipeline,
                        in_view: &TextureView,
                        out_view: &TextureView,
                        params: [f32; 4],
                        label: &str| {
            let ubo = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some(label),
                contents: bytemuck::bytes_of(&HaloUniforms { params }),
                usage: BufferUsages::UNIFORM,
            });
            let bg = device.create_bind_group(&BindGroupDescriptor {
                label: Some(label),
                layout: &self.halo_bgl,
                entries: &[
                    BindGroupEntry {
                        binding: 0,
                        resource: ubo.as_entire_binding(),
                    },
                    BindGroupEntry {
                        binding: 1,
                        resource: BindingResource::TextureView(in_view),
                    },
                    BindGroupEntry {
                        binding: 2,
                        resource: BindingResource::Sampler(&self.linear_sampler),
                    },
                ],
            });
            let mut rp = enc.begin_render_pass(&RenderPassDescriptor {
                label: Some(label),
                color_attachments: &[Some(RenderPassColorAttachment {
                    view: out_view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: Operations {
                        load: LoadOp::Clear(Color::BLACK),
                        store: StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            rp.set_pipeline(pipe);
            rp.set_bind_group(0, &bg, &[]);
            rp.draw(0..3, 0..1);
        };

        // 1. Highlight-gated downsample to quarter-res
        run_pass(
            encoder,
            &self.halo_prepare_pipeline,
            src_view,
            &self.halo_prep_view,
            [1.0, 0.0, if has_3d { 1.0 } else { 0.0 }, 0.0],
            "cinema-halo-prep-pass",
        );
        // 2. Near Gaussian (sigma = 1.0 quarter-texel = ~4 full px)
        run_pass(
            encoder,
            &self.halo_blur_pipeline,
            &self.halo_prep_view,
            &self.halo_tmp_view,
            [1.0, 0.0, 0.0, 0.0],
            "cinema-halo-near-h",
        );
        run_pass(
            encoder,
            &self.halo_blur_pipeline,
            &self.halo_tmp_view,
            &self.halo_near_view,
            [1.0, 1.0, 0.0, 0.0],
            "cinema-halo-near-v",
        );
        // 3. Far Gaussian (sigma = 4.0 quarter-texels = ~16 full px)
        run_pass(
            encoder,
            &self.halo_blur_pipeline,
            &self.halo_near_view,
            &self.halo_tmp_view,
            [4.0, 0.0, 0.0, 0.0],
            "cinema-halo-far-h",
        );
        run_pass(
            encoder,
            &self.halo_blur_pipeline,
            &self.halo_tmp_view,
            &self.halo_far_view,
            [4.0, 1.0, 0.0, 0.0],
            "cinema-halo-far-v",
        );
    }

    /// Evaluate the GPU dual-frame transition shader (`transition.wgsl`) from `trans_a_view` -> `trans_b_view`
    /// onto `target_view` (`Rgba8Unorm`).
    pub fn render_transition_pass(
        &self,
        device: &Device,
        encoder: &mut CommandEncoder,
        kind: TransitionKind,
        progress: f32,
        t_sec: f32,
        seed: u32,
        target_view: &TextureView,
    ) {
        let u_data = TransitionUniforms {
            params: [progress.clamp(0.0, 1.0), self.width as f32, self.height as f32, t_sec],
            extra: [kind.gpu_id(), seed, 0, 0],
        };
        let ubo = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("cinema-transition-ubo"),
            contents: bytemuck::bytes_of(&u_data),
            usage: BufferUsages::UNIFORM,
        });
        let bg = device.create_bind_group(&BindGroupDescriptor {
            label: Some("cinema-transition-bg"),
            layout: &self.transition_bgl,
            entries: &[
                BindGroupEntry {
                    binding: 0,
                    resource: ubo.as_entire_binding(),
                },
                BindGroupEntry {
                    binding: 1,
                    resource: BindingResource::TextureView(&self.trans_a_view),
                },
                BindGroupEntry {
                    binding: 2,
                    resource: BindingResource::TextureView(&self.trans_b_view),
                },
                BindGroupEntry {
                    binding: 3,
                    resource: BindingResource::Sampler(&self.linear_sampler),
                },
            ],
        });
        let mut rp = encoder.begin_render_pass(&RenderPassDescriptor {
            label: Some("cinema-transition-pass"),
            color_attachments: &[Some(RenderPassColorAttachment {
                view: target_view,
                depth_slice: None,
                resolve_target: None,
                ops: Operations {
                    load: LoadOp::Clear(Color::BLACK),
                    store: StoreOp::Store,
                },
            })],
            depth_stencil_attachment: None,
            timestamp_writes: None,
            occlusion_query_set: None,
            multiview_mask: None,
        });
        rp.set_pipeline(&self.transition_pipeline);
        rp.set_bind_group(0, &bg, &[]);
        rp.draw(0..3, 0..1);
    }

    fn ensure_texture(
        &mut self,
        device: &Device,
        queue: &Queue,
        assets: &mut AssetLibrary,
        src: &str,
    ) -> Result<()> {
        if self.texture_cache.contains_key(src) {
            return Ok(());
        }
        let img: Arc<DecodedImage> = assets.load_image(src)?;
        let entry = upload_rgba_texture(device, queue, src, &img);
        self.texture_cache.insert(src.to_string(), entry);
        Ok(())
    }

    /// Ensure an environment HDRI texture is uploaded: native Radiance `.hdr` (`#?RADIANCE` /
    /// `#?RGBE`) uploads directly to linear `Rgba16Float`, while 8-bit PNG/JPG/procedural maps
    /// use the existing `Rgba8Unorm` path identically.
    fn ensure_env_hdri_texture(
        &mut self,
        device: &Device,
        queue: &Queue,
        assets: &mut AssetLibrary,
        src: &str,
    ) -> Result<()> {
        if self.texture_cache.contains_key(src) {
            return Ok(());
        }
        if let Some(hdr) = assets.try_load_hdr_image(src)? {
            let entry = upload_hdr_rgba16f_texture(device, queue, src, &hdr);
            self.texture_cache.insert(src.to_string(), entry);
            return Ok(());
        }
        self.ensure_texture(device, queue, assets, src)
    }

    /// Ensure a material texture is ready for `scene_time_sec`. Static textures are cached once;
    /// video clips (`.mp4`/`.mov`/`.webm`/`.mkv` or `video://`) update a per-clip dynamic GPU
    /// texture in place via `queue.write_texture` whenever the decoded video frame advances.
    fn ensure_texture_at_time(
        &mut self,
        device: &Device,
        queue: &Queue,
        assets: &mut AssetLibrary,
        src: &str,
        scene_time_sec: f64,
    ) -> Result<()> {
        if !is_video_uri(src) {
            return self.ensure_texture(device, queue, assets, src);
        }
        let (img, clip_frame_idx) = assets.load_video_frame_uri(src, scene_time_sec)?;
        if let Some(entry) = self.video_texture_cache.get_mut(src)
            && entry.width == img.width
            && entry.height == img.height
        {
            if entry.last_frame_idx != clip_frame_idx {
                let size = Extent3d {
                    width: img.width,
                    height: img.height,
                    depth_or_array_layers: 1,
                };
                queue.write_texture(
                    TexelCopyTextureInfo {
                        texture: &entry.texture,
                        mip_level: 0,
                        origin: Origin3d::ZERO,
                        aspect: TextureAspect::All,
                    },
                    &img.rgba,
                    TexelCopyBufferLayout {
                        offset: 0,
                        bytes_per_row: Some(img.width * 4),
                        rows_per_image: Some(img.height),
                    },
                    size,
                );
                entry.has_alpha = img.rgba.chunks_exact(4).any(|px| px[3] < 252);
                entry.last_frame_idx = clip_frame_idx;
            }
            return Ok(());
        }

        let uploaded = upload_rgba_texture(device, queue, src, &img);
        let dyn_entry = GpuVideoTextureEntry {
            texture: uploaded._texture,
            view: uploaded.view,
            width: img.width,
            height: img.height,
            has_alpha: uploaded.has_alpha,
            last_frame_idx: clip_frame_idx,
        };
        self.video_texture_cache.insert(src.to_string(), dyn_entry);
        Ok(())
    }

    fn has_texture(&self, key: &str) -> bool {
        self.video_texture_cache.contains_key(key) || self.texture_cache.contains_key(key)
    }

    fn texture_has_alpha(&self, key: &str) -> bool {
        if let Some(v) = self.video_texture_cache.get(key) {
            return v.has_alpha;
        }
        self.texture_cache.get(key).is_some_and(|e| e.has_alpha)
    }

    fn get_texture_view(&self, key: &str) -> Option<&TextureView> {
        if let Some(v) = self.video_texture_cache.get(key) {
            return Some(&v.view);
        }
        self.texture_cache.get(key).map(|e| &e.view)
    }

    fn get_texture_dims(&self, key: &str) -> Option<(u32, u32)> {
        if let Some(v) = self.video_texture_cache.get(key) {
            return Some((v.width, v.height));
        }
        self.texture_cache.get(key).map(|e| (e.width, e.height))
    }

    /// Compile (once per SHA-256 source hash + y_flip) and cache a procedural shader pipeline.
    fn ensure_shader_pipeline(
        &mut self,
        device: &Device,
        source: &str,
        y_flip: bool,
    ) -> Result<String> {
        let key = format!(
            "{}:flip{}",
            cowrie_core::sha256::sha256_hex(source.as_bytes()),
            u8::from(y_flip)
        );
        if self.shader_cache.contains_key(&key) {
            return Ok(key);
        }

        let program = transpile_glsl_to_wgsl(source, y_flip)?;

        let error_scope = device.push_error_scope(ErrorFilter::Validation);
        let module = device.create_shader_module(ShaderModuleDescriptor {
            label: Some("cinema-shader-fx-module"),
            source: ShaderSource::Wgsl(program.wgsl.as_str().into()),
        });
        let pipeline = device.create_render_pipeline(&RenderPipelineDescriptor {
            label: Some("cinema-shader-fx-pipeline"),
            layout: Some(&self.shader_pipeline_layout),
            vertex: VertexState {
                module: &module,
                entry_point: Some(&program.vertex_entry),
                compilation_options: PipelineCompilationOptions::default(),
                buffers: &[],
            },
            primitive: PrimitiveState {
                topology: PrimitiveTopology::TriangleList,
                ..Default::default()
            },
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(FragmentState {
                module: &module,
                entry_point: Some(&program.fragment_entry),
                compilation_options: PipelineCompilationOptions::default(),
                targets: &[Some(ColorTargetState {
                    format: TextureFormat::Rgba16Float,
                    blend: None,
                    write_mask: ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });
        if let Some(err) = pollster::block_on(error_scope.pop()) {
            return Err(anyhow!("wgpu shader pipeline validation failed: {err}"));
        }

        self.shader_cache
            .insert(key.clone(), CachedShaderPipeline { program, pipeline });
        Ok(key)
    }

    fn ensure_glb(
        &mut self,
        device: &Device,
        queue: &Queue,
        assets: &AssetLibrary,
        src: &str,
    ) -> Result<Arc<GpuGlbScene>> {
        if let Some(m) = self.glb_cache.get(src) {
            return Ok(Arc::clone(m));
        }
        let bytes = assets
            .load_bytes(src)
            .with_context(|| format!("Failed loading GLB mesh `{src}`"))?;
        let scene = parse_glb_scene(&bytes)
            .with_context(|| format!("Failed parsing GLB mesh `{src}`"))?;
        // Upload all embedded glTF PBR images (baseColor, normal, metallicRoughness) into texture_cache
        for (idx, img_bytes) in scene.images.iter().enumerate() {
            if img_bytes.is_empty() {
                continue;
            }
            let key = format!("glb://{src}#img_{idx}");
            if self.texture_cache.contains_key(&key) {
                continue;
            }
            if let Ok(dyn_img) = image::load_from_memory(img_bytes) {
                let rgba = dyn_img.to_rgba8();
                let (w, h) = rgba.dimensions();
                if let Ok(decoded) = DecodedImage::from_rgba(w, h, rgba.into_raw()) {
                    let entry = upload_rgba_texture(device, queue, &key, &decoded);
                    self.texture_cache.insert(key, entry);
                }
            }
        }
        // Upload static GLB vertex & index buffers ONCE into GPU memory
        let prim_buffers = scene
            .primitives
            .iter()
            .map(|prim| {
                let vbuf = Arc::new(device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some("cinema-glb-vbuf"),
                    contents: bytemuck::cast_slice(&prim.mesh.vertices),
                    usage: BufferUsages::VERTEX,
                }));
                let ibuf = Arc::new(device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some("cinema-glb-ibuf"),
                    contents: bytemuck::cast_slice(&prim.mesh.indices),
                    usage: BufferUsages::INDEX,
                }));
                GpuMeshBuffers {
                    vbuf,
                    ibuf,
                    index_count: prim.mesh.indices.len() as u32,
                }
            })
            .collect();
        let entry = Arc::new(GpuGlbScene { scene, prim_buffers });
        self.glb_cache.insert(src.to_string(), Arc::clone(&entry));
        Ok(entry)
    }

    /// Encode the optional 3D PBR + 2.5D archival cutout sub-pass, Vizvim quarter-res Halation field,
    /// and Cinema Grade / Film Stock / AgX / OpenDRT / `.cube` LUT / Vello 2D overlay composite
    /// onto `target_view` (`Rgba8Unorm`).
    #[allow(clippy::too_many_arguments)]
    pub fn render_cinema_pass(
        &mut self,
        device: &Device,
        queue: &Queue,
        encoder: &mut CommandEncoder,
        cinema: &CinemaConfig,
        has_3d: bool,
        grade_override: Option<&CinemaGradeConfig>,
        assets: &mut AssetLibrary,
        frame_u32: u32,
        fps: f64,
        base_color: vello::peniko::Color,
        target: CinemaRenderTarget<'_>,
        clear_target: bool,
        slice_alpha: f32,
        clip_x_norm: Option<[f32; 2]>,
    ) -> Result<()> {
        self.render_cinema_pass_with_shader(
            device,
            queue,
            encoder,
            cinema,
            has_3d,
            None,
            grade_override,
            assets,
            frame_u32,
            fps,
            None,
            base_color,
            target,
            clear_target,
            slice_alpha,
            clip_x_norm,
        )
    }

    /// Encode optional procedural GLSL/Shadertoy/WGSL shader layer, optional 3D PBR + 2.5D cutouts,
    /// Vizvim quarter-res Halation field, and Cinema Grade / Film Stock / LUT / Vello 2D overlay.
    #[allow(clippy::too_many_arguments)]
    pub fn render_cinema_pass_with_shader(
        &mut self,
        device: &Device,
        queue: &Queue,
        encoder: &mut CommandEncoder,
        cinema: &CinemaConfig,
        has_3d: bool,
        shader: Option<&ShaderLayerConfig>,
        grade_override: Option<&CinemaGradeConfig>,
        assets: &mut AssetLibrary,
        frame_u32: u32,
        fps: f64,
        time_sec_override: Option<f64>,
        base_color: vello::peniko::Color,
        target: CinemaRenderTarget<'_>,
        clear_target: bool,
        slice_alpha: f32,
        clip_x_norm: Option<[f32; 2]>,
    ) -> Result<()> {
        let f = frame_u32 as f64;
        let prev_f = (f - 1.0).max(0.0);
        let t_sec_f64 = time_sec_override.unwrap_or(f / fps.max(1.0));
        let t_sec = t_sec_f64 as f32;
        let aspect = (self.width as f32) / (self.height.max(1) as f32);

        let cam = eval_camera(&cinema.camera, f, fps, aspect);
        let prev_cam = eval_camera(&cinema.camera, prev_f, fps, aspect);

        let bg_lin_r = (base_color.components[0].max(0.0) as f64).powf(2.2);
        let bg_lin_g = (base_color.components[1].max(0.0) as f64).powf(2.2);
        let bg_lin_b = (base_color.components[2].max(0.0) as f64).powf(2.2);

        let has_shader = shader.is_some();
        let has_hdr_base = has_3d || has_shader;

        // Pass 0S: Procedural GLSL / Shadertoy / WGSL shader -> shader_rt -> linear HDR (+ aux=(80,0,0,0))
        if let Some(shader_cfg) = shader {
            let source = resolve_shader_source(shader_cfg, assets)?;
            let cache_key = self.ensure_shader_pipeline(device, &source, shader_cfg.y_flip)?;

            let mut channel_dims = [(1u32, 1u32); 4];
            let mut channel_keys: [Option<String>; 4] = [None, None, None, None];
            for (idx, ch_opt) in shader_cfg.channels.iter().enumerate() {
                if let Some(ch_src) = ch_opt.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
                    self.ensure_texture_at_time(device, queue, assets, ch_src, t_sec_f64)?;
                    channel_dims[idx] = self.get_texture_dims(ch_src).unwrap_or((1, 1));
                    channel_keys[idx] = Some(ch_src.to_string());
                }
            }

            let cached = self
                .shader_cache
                .get(&cache_key)
                .expect("shader pipeline cached");
            let u_data = eval_shader_uniforms(
                shader_cfg,
                &cached.program,
                self.width,
                self.height,
                frame_u32,
                fps,
                time_sec_override,
                channel_dims,
            );
            let shader_ubo = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("cinema-shader-fx-ubo"),
                contents: bytemuck::bytes_of(&u_data),
                usage: BufferUsages::UNIFORM,
            });
            let ch_view = |idx: usize| -> &TextureView {
                channel_keys[idx]
                    .as_deref()
                    .and_then(|k| self.get_texture_view(k))
                    .unwrap_or(&self.black_tex.view)
            };
            let shader_bg = device.create_bind_group(&BindGroupDescriptor {
                label: Some("cinema-shader-fx-bg"),
                layout: &self.shader_bgl,
                entries: &[
                    BindGroupEntry {
                        binding: 0,
                        resource: shader_ubo.as_entire_binding(),
                    },
                    BindGroupEntry {
                        binding: 1,
                        resource: BindingResource::TextureView(ch_view(0)),
                    },
                    BindGroupEntry {
                        binding: 2,
                        resource: BindingResource::TextureView(ch_view(1)),
                    },
                    BindGroupEntry {
                        binding: 3,
                        resource: BindingResource::TextureView(ch_view(2)),
                    },
                    BindGroupEntry {
                        binding: 4,
                        resource: BindingResource::TextureView(ch_view(3)),
                    },
                    BindGroupEntry {
                        binding: 5,
                        resource: BindingResource::Sampler(&self.linear_sampler),
                    },
                ],
            });

            {
                let mut rp = encoder.begin_render_pass(&RenderPassDescriptor {
                    label: Some("cinema-shader-fx-pass"),
                    color_attachments: &[Some(RenderPassColorAttachment {
                        view: &self.shader_rt_view,
                        depth_slice: None,
                        resolve_target: None,
                        ops: Operations {
                            load: LoadOp::Clear(Color::BLACK),
                            store: StoreOp::Store,
                        },
                    })],
                    depth_stencil_attachment: None,
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
                rp.set_pipeline(&cached.pipeline);
                rp.set_bind_group(0, &shader_bg, &[]);
                rp.draw(0..3, 0..1);
            }

            // Compose shader_rt (display sRGB) -> linear HDR + far-plane aux (80, 0, 0, 0)
            let shader_opacity = eval_anim(&shader_cfg.opacity, f, fps).clamp(0.0, 1.0) as f32;
            let comp_u = ShaderComposeUniforms {
                base_color_lin: [bg_lin_r as f32, bg_lin_g as f32, bg_lin_b as f32, 1.0],
                params: [shader_opacity, shader_cfg.blend_mode.gpu_id() as f32, 0.0, 0.0],
            };
            let comp_ubo = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("cinema-shader-compose-ubo"),
                contents: bytemuck::bytes_of(&comp_u),
                usage: BufferUsages::UNIFORM,
            });
            let comp_bg = device.create_bind_group(&BindGroupDescriptor {
                label: Some("cinema-shader-compose-bg"),
                layout: &self.shader_compose_bgl,
                entries: &[
                    BindGroupEntry {
                        binding: 0,
                        resource: comp_ubo.as_entire_binding(),
                    },
                    BindGroupEntry {
                        binding: 1,
                        resource: BindingResource::TextureView(&self.shader_rt_view),
                    },
                    BindGroupEntry {
                        binding: 2,
                        resource: BindingResource::Sampler(&self.linear_sampler),
                    },
                ],
            });
            let (dst_hdr, dst_aux, comp_pipe) = if has_3d {
                (
                    &self.hdr_msaa_view,
                    &self.aux_msaa_view,
                    &self.shader_compose_4x_pipeline,
                )
            } else {
                (
                    &self.hdr_view,
                    &self.aux_view,
                    &self.shader_compose_1x_pipeline,
                )
            };
            {
                let mut rp = encoder.begin_render_pass(&RenderPassDescriptor {
                    label: Some("cinema-shader-compose-pass"),
                    color_attachments: &[
                        Some(RenderPassColorAttachment {
                            view: dst_hdr,
                            depth_slice: None,
                            resolve_target: None,
                            ops: Operations {
                                load: LoadOp::Clear(Color::BLACK),
                                store: StoreOp::Store,
                            },
                        }),
                        Some(RenderPassColorAttachment {
                            view: dst_aux,
                            depth_slice: None,
                            resolve_target: None,
                            ops: Operations {
                                load: LoadOp::Clear(Color {
                                    r: 80.0,
                                    g: 0.0,
                                    b: 0.0,
                                    a: 0.0,
                                }),
                                store: StoreOp::Store,
                            },
                        }),
                    ],
                    depth_stencil_attachment: None,
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
                rp.set_pipeline(comp_pipe);
                rp.set_bind_group(0, &comp_bg, &[]);
                rp.draw(0..3, 0..1);
            }
        }

        if has_3d {
            // Assemble up to 4 lights (provide sensible cinematic default key + rim if none specified)
            let mut light_pos = [[0.0_f32; 4]; 4];
            let mut light_col = [[0.0_f32; 4]; 4];
            if cinema.lights.is_empty() {
                light_pos[0] = [3.5, 4.5, 5.0, 0.0];
                light_col[0] = [1.0, 0.92, 0.80, 3.2];
                light_pos[1] = [-3.0, 2.0, -2.5, 0.0];
                light_col[1] = [0.95, 0.28, 0.22, 2.4];
            } else {
                for (i, l) in cinema.lights.iter().take(4).enumerate() {
                    light_pos[i] = [
                        eval_anim(&l.position[0], f, fps) as f32,
                        eval_anim(&l.position[1], f, fps) as f32,
                        eval_anim(&l.position[2], f, fps) as f32,
                        if l.directional { 1.0 } else { 0.0 },
                    ];
                    let c = eval_color_rgb(&l.color, f);
                    let inten = eval_anim(&l.intensity, f, fps) as f32;
                    light_col[i] = [c[0], c[1], c[2], inten];
                }
            }

            let amb_c = eval_color_rgb(&cinema.ambient_color, f);
            let fog_c = cinema
                .fog_color
                .as_ref()
                .map(|c| eval_color_rgb(c, f))
                .unwrap_or([
                    base_color.components[0],
                    base_color.components[1],
                    base_color.components[2],
                    1.0,
                ]);

            // Optional equirectangular environment HDRI texture (native `.hdr` -> Rgba16Float, 8-bit -> Rgba8Unorm)
            let env_hdri_key = cinema.env_hdri.as_deref().map(str::trim).filter(|s| !s.is_empty());
            if let Some(ek) = env_hdri_key {
                self.ensure_env_hdri_texture(device, queue, assets, ek)?;
            }
            let env_hdri_mode: f32 = env_hdri_key
                .and_then(|k| self.texture_cache.get(k))
                .map(|e| if e.is_hdr_float { 2.0 } else { 1.0 })
                .unwrap_or(0.0);

            // Pre-build all visible 3D & 2.5D draws and upload referenced textures
            let mut draws: Vec<PreparedDraw> = Vec::with_capacity(cinema.objects.len() + 2);
            for obj in &cinema.objects {
                if let Some([s, e]) = obj.visible_range
                    && (frame_u32 < s || frame_u32 >= e)
                {
                    continue;
                }
                let opacity = eval_anim(&obj.material.opacity, f, fps).clamp(0.0, 1.0) as f32;
                if opacity <= 1e-4 {
                    continue;
                }

                let model = eval_transform3d(&obj.transform, f, fps);
                let prev_model = eval_transform3d(&obj.transform, prev_f, fps);
                let base_col = eval_color_rgb(&obj.material.color, f);
                let em_col = obj
                    .material
                    .emissive
                    .as_ref()
                    .map(|c| eval_color_rgb(c, f))
                    .unwrap_or([0.0, 0.0, 0.0, 1.0]);
                let em_str = eval_anim(&obj.material.emissive_strength, f, fps) as f32;
                let rim_col = obj
                    .material
                    .rim_color
                    .as_ref()
                    .map(|c| eval_color_rgb(c, f))
                    .unwrap_or([1.0, 0.95, 0.90, 1.0]);
                let rim_str = eval_anim(&obj.material.rim_strength, f, fps) as f32;

                let preloaded_glb = match &obj.kind {
                    CinemaObjectKind::GltfMesh { src, .. } => {
                        Some((src.clone(), self.ensure_glb(device, queue, assets, src)?))
                    }
                    _ => None,
                };

                // Auto-pair procedural PBR normal & ORM maps when a lit procedural surface has no explicit overrides
                let auto_pbr_maps = |tex_opt: &Option<String>,
                                     norm_opt: Option<String>,
                                     mr_opt: Option<String>,
                                     unlit: bool|
                 -> (Option<String>, Option<String>) {
                    if unlit || norm_opt.is_some() || mr_opt.is_some() {
                        return (norm_opt, mr_opt);
                    }
                    match tex_opt.as_deref() {
                        Some("procedural://wood_desk") => (
                            Some("procedural://wood_desk_normal".to_string()),
                            Some("procedural://wood_desk_mr".to_string()),
                        ),
                        Some("procedural://brushed_metal") => (
                            Some("procedural://brushed_metal_normal".to_string()),
                            Some("procedural://brushed_metal_mr".to_string()),
                        ),
                        Some("procedural://radial_metal") => (
                            Some("procedural://radial_metal_normal".to_string()),
                            Some("procedural://radial_metal_mr".to_string()),
                        ),
                        _ => (norm_opt, mr_opt),
                    }
                };

                let mut push_draw_full = |mesh_opt: Option<MeshData>,
                                          cached_opt: Option<GpuMeshBuffers>,
                                          m: Mat4,
                                          pm: Mat4,
                                          tex_opt: Option<String>,
                                          norm_in: Option<String>,
                                          mr_in: Option<String>,
                                          col: [f32; 4],
                                          em: [f32; 4],
                                          metallic: f32,
                                          roughness: f32,
                                          normal_scale: f32,
                                          unlit_override: Option<bool>,
                                          op_override: Option<f32>,
                                          casts_shadow: bool,
                                          additive: bool,
                                          local_radius: f32|
                 -> Result<()> {
                    let unlit = unlit_override.unwrap_or(obj.material.unlit);
                    let (norm_opt, mr_opt) = auto_pbr_maps(&tex_opt, norm_in, mr_in, unlit);
                    if let Some(ref t) = tex_opt
                        && !t.starts_with("glb://")
                    {
                        self.ensure_texture_at_time(device, queue, assets, t, t_sec_f64)?;
                    }
                    if let Some(ref n) = norm_opt
                        && !n.starts_with("glb://")
                    {
                        self.ensure_texture_at_time(device, queue, assets, n, t_sec_f64)?;
                    }
                    if let Some(ref mr) = mr_opt
                        && !mr.starts_with("glb://")
                    {
                        self.ensure_texture_at_time(device, queue, assets, mr, t_sec_f64)?;
                    }
                    let center_world = m.transform_point([0.0, 0.0, 0.0]);
                    let center_view = cam.view.transform_point(center_world);
                    let sx = Vec3([m.0[0][0], m.0[0][1], m.0[0][2]]).len();
                    let sy = Vec3([m.0[1][0], m.0[1][1], m.0[1][2]]).len();
                    let sz = Vec3([m.0[2][0], m.0[2][1], m.0[2][2]]).len();
                    let world_radius = (local_radius * sx.max(sy).max(sz)).max(0.25);
                    let op = op_override.unwrap_or(opacity);
                    let tex_has_alpha = tex_opt
                        .as_deref()
                        .is_some_and(|k| self.texture_has_alpha(k));
                    let blend_mode = if additive {
                        DrawBlendMode::Additive
                    } else if op < 0.995 || col[3] < 0.995 || tex_has_alpha {
                        DrawBlendMode::Alpha
                    } else {
                        DrawBlendMode::Opaque
                    };
                    let has_norm = norm_opt
                        .as_deref()
                        .is_some_and(|k| self.has_texture(k));
                    let has_mr = mr_opt
                        .as_deref()
                        .is_some_and(|k| self.has_texture(k));
                    draws.push(PreparedDraw {
                        mesh: mesh_opt,
                        cached_buffers: cached_opt,
                        uniforms: ObjectUniforms {
                            model: m.0,
                            prev_model: pm.0,
                            base_color: col,
                            emissive: em,
                            rim: [rim_col[0], rim_col[1], rim_col[2], rim_str],
                            params: [metallic, roughness, if unlit { 1.0 } else { 0.0 }, op],
                            extra: [
                                if has_norm { 1.0 } else { 0.0 },
                                if has_mr { 1.0 } else { 0.0 },
                                if unlit || additive { 0.0 } else { 1.0 },
                                normal_scale,
                            ],
                        },
                        texture_key: tex_opt,
                        normal_key: norm_opt,
                        mr_key: mr_opt,
                        blend_mode,
                        casts_shadow: casts_shadow && !unlit && !additive && op > 0.25,
                        depth_sort_key: -center_view[2],
                        world_center: center_world,
                        world_radius,
                    });
                    Ok(())
                };

                let mut push_draw = |mesh: MeshData,
                                     m: Mat4,
                                     pm: Mat4,
                                     tex_opt: Option<String>,
                                     col: [f32; 4],
                                     em: [f32; 4],
                                     unlit_override: Option<bool>,
                                     op_override: Option<f32>|
                 -> Result<()> {
                    let local_r = mesh
                        .vertices
                        .iter()
                        .map(|v| (v.pos[0] * v.pos[0] + v.pos[1] * v.pos[1] + v.pos[2] * v.pos[2]).sqrt())
                        .fold(0.5_f32, f32::max);
                    push_draw_full(
                        Some(mesh),
                        None,
                        m,
                        pm,
                        tex_opt,
                        obj.material.normal_texture.clone(),
                        obj.material.mr_texture.clone(),
                        col,
                        em,
                        obj.material.metallic,
                        obj.material.roughness,
                        1.0,
                        unlit_override,
                        op_override,
                        true,
                        false,
                        local_r,
                    )
                };

                match &obj.kind {
                    CinemaObjectKind::Plane3d {
                        width,
                        height,
                        polaroid_border,
                    } => {
                        if *polaroid_border {
                            let mat_w = width * 1.12;
                            let mat_h = height * 1.24;
                            let offset = Mat4::translate([0.0, -height * 0.055, -0.015]);
                            push_draw(
                                build_box_mesh(mat_w, mat_h, 0.018),
                                model.mul(offset),
                                prev_model.mul(offset),
                                None,
                                [0.95, 0.93, 0.87, 1.0],
                                [0.0, 0.0, 0.0, 0.0],
                                Some(false),
                                Some(opacity),
                            )?;
                        }
                        push_draw(
                            build_plane_mesh(*width, *height),
                            model,
                            prev_model,
                            obj.material.texture.clone(),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                    }
                    CinemaObjectKind::Box3d { width, height, depth } => {
                        push_draw(
                            build_box_mesh(*width, *height, *depth),
                            model,
                            prev_model,
                            obj.material.texture.clone(),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                    }
                    CinemaObjectKind::Cylinder3d {
                        radius,
                        height,
                        segments,
                    } => {
                        push_draw(
                            build_cylinder_mesh(*radius, *height, *segments),
                            model,
                            prev_model,
                            obj.material.texture.clone(),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                    }
                    CinemaObjectKind::Disc3d {
                        outer_radius,
                        inner_radius,
                        thickness,
                        slots,
                        segments,
                    } => {
                        push_draw(
                            build_slotted_disc_mesh(*outer_radius, *inner_radius, *thickness, *slots, *segments),
                            model,
                            prev_model,
                            obj.material.texture.clone(),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                    }
                    CinemaObjectKind::Gear3d {
                        outer_radius,
                        inner_radius,
                        thickness,
                        teeth,
                    } => {
                        push_draw(
                            build_gear_mesh(*outer_radius, *inner_radius, *thickness, *teeth),
                            model,
                            prev_model,
                            obj.material.texture.clone(),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                    }
                    CinemaObjectKind::DoorPair3d {
                        total_width,
                        height,
                        thickness,
                        open,
                        left_texture,
                        right_texture,
                    } => {
                        let op_now = eval_anim(open, f, fps).clamp(0.0, 1.0) as f32;
                        let op_prev = eval_anim(open, prev_f, fps).clamp(0.0, 1.0) as f32;
                        let leaf_w = total_width * 0.5;
                        let slide_now = leaf_w * 0.5 + op_now * leaf_w * 0.92;
                        let slide_prev = leaf_w * 0.5 + op_prev * leaf_w * 0.92;
                        let ltex = left_texture
                            .clone()
                            .unwrap_or_else(|| "procedural://steel_door_left".to_string());
                        let rtex = right_texture
                            .clone()
                            .unwrap_or_else(|| "procedural://steel_door_right".to_string());

                        push_draw(
                            build_box_mesh(leaf_w, *height, *thickness),
                            model.mul(Mat4::translate([-slide_now, 0.0, 0.0])),
                            prev_model.mul(Mat4::translate([-slide_prev, 0.0, 0.0])),
                            Some(ltex),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                        push_draw(
                            build_box_mesh(leaf_w, *height, *thickness),
                            model.mul(Mat4::translate([slide_now, 0.0, 0.0])),
                            prev_model.mul(Mat4::translate([slide_prev, 0.0, 0.0])),
                            Some(rtex),
                            base_col,
                            [em_col[0], em_col[1], em_col[2], em_str],
                            None,
                            None,
                        )?;
                    }
                    CinemaObjectKind::SparkEmitter3d {
                        count,
                        radius,
                        speed,
                        streak_length,
                        seed,
                    } => {
                        let mesh = build_sparks_mesh(*count, *radius, *speed, *streak_length, *seed, t_sec);
                        let spark_em = if em_str > 0.01 {
                            [em_col[0], em_col[1], em_col[2], em_str]
                        } else {
                            [1.0, 0.72, 0.35, 3.2]
                        };
                        let spark_tex = obj
                            .material
                            .texture
                            .clone()
                            .unwrap_or_else(|| "procedural://spark_streak".to_string());
                        push_draw_full(
                            Some(mesh),
                            None,
                            model,
                            prev_model,
                            Some(spark_tex),
                            None,
                            None,
                            [1.0, 0.92, 0.72, 1.0],
                            spark_em,
                            0.0,
                            1.0,
                            1.0,
                            Some(true),
                            None,
                            false,
                            true,
                            *radius + *streak_length,
                        )?;
                    }
                    CinemaObjectKind::GltfMesh {
                        auto_fit_size,
                        ground_bottom,
                        anim_clip,
                        anim_speed,
                        anim_loop,
                        ..
                    } => {
                        let (src_key, gpu_glb) = preloaded_glb.expect("preloaded glb");
                        let glb_scene = &gpu_glb.scene;
                        let fit_m = auto_fit_size
                            .map(|sz| glb_scene.auto_fit_matrix(sz, *ground_bottom))
                            .unwrap_or(Mat4::IDENTITY);
                        let m_world = model.mul(fit_m);
                        let pm_world = prev_model.mul(fit_m);
                        let prev_t_sec = (prev_f / fps.max(1.0)) as f32;
                        let anim_pair = anim_clip
                            .filter(|&clip| glb_scene.has_animations() && clip < glb_scene.animations.len())
                            .map(|clip| {
                                (
                                    glb_scene.eval_animated_node_matrices(clip, t_sec * *anim_speed, *anim_loop),
                                    glb_scene.eval_animated_node_matrices(clip, prev_t_sec * *anim_speed, *anim_loop),
                                )
                            });
                        let local_ext = [
                            glb_scene.bounds_max[0] - glb_scene.bounds_min[0],
                            glb_scene.bounds_max[1] - glb_scene.bounds_min[1],
                            glb_scene.bounds_max[2] - glb_scene.bounds_min[2],
                        ];
                        let local_r = 0.5
                            * (local_ext[0] * local_ext[0]
                                + local_ext[1] * local_ext[1]
                                + local_ext[2] * local_ext[2])
                                .sqrt()
                                .max(0.5);
                        for (prim_idx, (prim, bufs)) in glb_scene.primitives.iter().zip(gpu_glb.prim_buffers.iter()).enumerate() {
                            let (prim_m, prim_pm) = if let Some((ref cur_w, ref prev_w)) = anim_pair {
                                (
                                    m_world.mul(glb_scene.primitive_delta_from_node_matrices(prim_idx, cur_w)),
                                    pm_world.mul(glb_scene.primitive_delta_from_node_matrices(prim_idx, prev_w)),
                                )
                            } else {
                                (m_world, pm_world)
                            };
                            let prim_albedo = obj.material.texture.clone().or_else(|| {
                                prim.base_color_image_idx
                                    .map(|idx| format!("glb://{src_key}#img_{idx}"))
                            });
                            let prim_norm = obj.material.normal_texture.clone().or_else(|| {
                                prim.normal_image_idx
                                    .map(|idx| format!("glb://{src_key}#img_{idx}"))
                            });
                            let prim_mr = obj.material.mr_texture.clone().or_else(|| {
                                prim.mr_image_idx
                                    .map(|idx| format!("glb://{src_key}#img_{idx}"))
                            });
                            let col = [
                                base_col[0] * prim.base_color_factor[0],
                                base_col[1] * prim.base_color_factor[1],
                                base_col[2] * prim.base_color_factor[2],
                                base_col[3] * prim.base_color_factor[3],
                            ];
                            let prim_em = if em_str > 0.001 {
                                [em_col[0], em_col[1], em_col[2], em_str]
                            } else if prim.emissive_factor[0] > 0.001
                                || prim.emissive_factor[1] > 0.001
                                || prim.emissive_factor[2] > 0.001
                            {
                                [
                                    prim.emissive_factor[0],
                                    prim.emissive_factor[1],
                                    prim.emissive_factor[2],
                                    1.0,
                                ]
                            } else {
                                [0.0, 0.0, 0.0, 0.0]
                            };
                            let has_glb_pbr = prim.mr_image_idx.is_some()
                                || prim.base_color_image_idx.is_some();
                            let metal = if has_glb_pbr {
                                prim.metallic_factor
                            } else {
                                obj.material.metallic
                            };
                            let rough = if has_glb_pbr {
                                prim.roughness_factor
                            } else {
                                obj.material.roughness
                            };
                            push_draw_full(
                                None,
                                Some(GpuMeshBuffers {
                                    vbuf: Arc::clone(&bufs.vbuf),
                                    ibuf: Arc::clone(&bufs.ibuf),
                                    index_count: bufs.index_count,
                                }),
                                prim_m,
                                prim_pm,
                                prim_albedo,
                                prim_norm,
                                prim_mr,
                                col,
                                prim_em,
                                metal,
                                rough,
                                prim.normal_scale,
                                None,
                                None,
                                true,
                                false,
                                local_r,
                            )?;
                        }
                    }
                }
            }

            // Tightly fit the key-light orthographic shadow frustum to active shadow-casting draws
            let mut caster_sum = [0.0_f32; 3];
            let mut caster_cnt = 0.0_f32;
            for d in &draws {
                if d.casts_shadow && d.world_radius < 12.0 {
                    caster_sum[0] += d.world_center[0];
                    caster_sum[1] += d.world_center[1];
                    caster_sum[2] += d.world_center[2];
                    caster_cnt += 1.0;
                }
            }
            let key_target = if caster_cnt > 0.0 {
                let c = Vec3([
                    caster_sum[0] / caster_cnt,
                    caster_sum[1] / caster_cnt,
                    caster_sum[2] / caster_cnt,
                ]);
                // Blend 65% shadow casters centroid + 35% camera target so hero zone stays centered
                Vec3([
                    c.0[0] * 0.65 + cam.target.0[0] * 0.35,
                    c.0[1] * 0.65 + cam.target.0[1] * 0.35,
                    c.0[2] * 0.65 + cam.target.0[2] * 0.35,
                ])
            } else {
                cam.target
            };
            let mut shadow_half_ext = 2.8_f32;
            for d in &draws {
                if d.casts_shadow && d.world_radius < 12.0 {
                    let dist = Vec3(d.world_center).sub(key_target).len() + d.world_radius;
                    shadow_half_ext = shadow_half_ext.max(dist);
                }
            }
            let shadow_half_ext = shadow_half_ext.clamp(2.8, 12.0);
            let key_eye = if light_pos[0][3] > 0.5 {
                let d = Vec3([light_pos[0][0], light_pos[0][1], light_pos[0][2]]).normalize();
                key_target.add(d.scale(shadow_half_ext * 2.4 + 4.0))
            } else {
                let raw = Vec3([light_pos[0][0], light_pos[0][1], light_pos[0][2]]);
                let d = raw.sub(key_target);
                if d.len() < 1.5 {
                    key_target.add(Vec3([4.0, 7.0, 5.0]))
                } else {
                    key_target.add(d.normalize().scale(d.len().clamp(5.5, 18.0)))
                }
            };
            let light_view = Mat4::look_at_rh(key_eye, key_target, 0.0);
            let light_proj = Mat4::orthographic_rh(
                -shadow_half_ext,
                shadow_half_ext,
                -shadow_half_ext,
                shadow_half_ext,
                0.4,
                shadow_half_ext * 5.0 + 18.0,
            );
            let light_view_proj = light_proj.mul(light_view);

            let frame_uniforms = FrameUniforms {
                view: cam.view.0,
                view_proj: cam.view_proj.0,
                prev_view_proj: prev_cam.view_proj.0,
                light_view_proj: light_view_proj.0,
                camera_pos: [cam.eye.0[0], cam.eye.0[1], cam.eye.0[2], 1.0],
                ambient: [amb_c[0], amb_c[1], amb_c[2], cinema.ambient_strength as f32],
                fog: [fog_c[0], fog_c[1], fog_c[2], cinema.fog_density as f32],
                env_params: [
                    0.85,
                    (cinema.env_intensity as f32).clamp(0.0, 4.0),
                    1.0,
                    env_hdri_mode,
                ],
                light_pos,
                light_col,
            };

            let mut opaque_draws: Vec<PreparedDraw> = Vec::new();
            let mut alpha_draws: Vec<PreparedDraw> = Vec::new();
            let mut additive_draws: Vec<PreparedDraw> = Vec::new();
            for d in draws {
                match d.blend_mode {
                    DrawBlendMode::Opaque => opaque_draws.push(d),
                    DrawBlendMode::Alpha => alpha_draws.push(d),
                    DrawBlendMode::Additive => additive_draws.push(d),
                }
            }
            alpha_draws.sort_by(|a, b| {
                b.depth_sort_key
                    .partial_cmp(&a.depth_sort_key)
                    .unwrap_or(std::cmp::Ordering::Equal)
            });

            let frame_buf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                label: Some("cinema-frame-ubo"),
                contents: bytemuck::bytes_of(&frame_uniforms),
                usage: BufferUsages::UNIFORM,
            });
            let shadow_frame_bg = device.create_bind_group(&BindGroupDescriptor {
                label: Some("cinema-shadow-frame-bg"),
                layout: &self.shadow_frame_bgl,
                entries: &[BindGroupEntry {
                    binding: 0,
                    resource: frame_buf.as_entire_binding(),
                }],
            });
            let env_view = env_hdri_key
                .and_then(|k| self.texture_cache.get(k))
                .map(|e| &e.view)
                .unwrap_or(&self.white_tex.view);
            let frame_bg = device.create_bind_group(&BindGroupDescriptor {
                label: Some("cinema-frame-bg"),
                layout: &self.frame_bgl,
                entries: &[
                    BindGroupEntry {
                        binding: 0,
                        resource: frame_buf.as_entire_binding(),
                    },
                    BindGroupEntry {
                        binding: 1,
                        resource: BindingResource::TextureView(&self.shadow_view),
                    },
                    BindGroupEntry {
                        binding: 2,
                        resource: BindingResource::Sampler(&self.shadow_sampler),
                    },
                    BindGroupEntry {
                        binding: 3,
                        resource: BindingResource::TextureView(env_view),
                    },
                    BindGroupEntry {
                        binding: 4,
                        resource: BindingResource::Sampler(&self.linear_sampler),
                    },
                ],
            });

            struct GpuDrawItem {
                vbuf: Arc<wgpu::Buffer>,
                ibuf: Arc<wgpu::Buffer>,
                index_count: u32,
                bg: BindGroup,
                blend_mode: DrawBlendMode,
                casts_shadow: bool,
            }

            let mut gpu_draws: Vec<GpuDrawItem> =
                Vec::with_capacity(opaque_draws.len() + alpha_draws.len() + additive_draws.len());
            for d in opaque_draws
                .into_iter()
                .chain(alpha_draws.into_iter())
                .chain(additive_draws.into_iter())
            {
                let (vbuf, ibuf, index_count) = if let Some(cached) = d.cached_buffers {
                    if cached.index_count == 0 {
                        continue;
                    }
                    (cached.vbuf, cached.ibuf, cached.index_count)
                } else if let Some(mesh) = d.mesh {
                    if mesh.indices.is_empty() {
                        continue;
                    }
                    let vb = Arc::new(device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("cinema-vbuf"),
                        contents: bytemuck::cast_slice(&mesh.vertices),
                        usage: BufferUsages::VERTEX,
                    }));
                    let ib = Arc::new(device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                        label: Some("cinema-ibuf"),
                        contents: bytemuck::cast_slice(&mesh.indices),
                        usage: BufferUsages::INDEX,
                    }));
                    (vb, ib, mesh.indices.len() as u32)
                } else {
                    continue;
                };
                let ubo = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some("cinema-obj-ubo"),
                    contents: bytemuck::bytes_of(&d.uniforms),
                    usage: BufferUsages::UNIFORM,
                });
                let tex_view = d
                    .texture_key
                    .as_deref()
                    .and_then(|k| self.get_texture_view(k))
                    .unwrap_or(&self.white_tex.view);
                let norm_view = d
                    .normal_key
                    .as_deref()
                    .and_then(|k| self.get_texture_view(k))
                    .unwrap_or(&self.flat_normal_tex.view);
                let mr_view = d
                    .mr_key
                    .as_deref()
                    .and_then(|k| self.get_texture_view(k))
                    .unwrap_or(&self.white_tex.view);
                let bg = device.create_bind_group(&BindGroupDescriptor {
                    label: Some("cinema-obj-bg"),
                    layout: &self.object_bgl,
                    entries: &[
                        BindGroupEntry {
                            binding: 0,
                            resource: ubo.as_entire_binding(),
                        },
                        BindGroupEntry {
                            binding: 1,
                            resource: BindingResource::TextureView(tex_view),
                        },
                        BindGroupEntry {
                            binding: 2,
                            resource: BindingResource::Sampler(&self.linear_sampler),
                        },
                        BindGroupEntry {
                            binding: 3,
                            resource: BindingResource::TextureView(norm_view),
                        },
                        BindGroupEntry {
                            binding: 4,
                            resource: BindingResource::TextureView(mr_view),
                        },
                    ],
                });
                gpu_draws.push(GpuDrawItem {
                    vbuf,
                    ibuf,
                    index_count,
                    bg,
                    blend_mode: d.blend_mode,
                    casts_shadow: d.casts_shadow,
                });
            }

            // Pass 0: Key-Light 2048x2048 Shadow Map Depth Pass
            {
                let mut sp = encoder.begin_render_pass(&RenderPassDescriptor {
                    label: Some("cinema-shadow-pass"),
                    color_attachments: &[],
                    depth_stencil_attachment: Some(RenderPassDepthStencilAttachment {
                        view: &self.shadow_view,
                        depth_ops: Some(Operations {
                            load: LoadOp::Clear(1.0),
                            store: StoreOp::Store,
                        }),
                        stencil_ops: None,
                    }),
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
                sp.set_pipeline(&self.shadow_pipeline);
                sp.set_bind_group(0, &shadow_frame_bg, &[]);
                for item in &gpu_draws {
                    if !item.casts_shadow {
                        continue;
                    }
                    sp.set_bind_group(1, &item.bg, &[]);
                    sp.set_vertex_buffer(0, item.vbuf.slice(..));
                    sp.set_index_buffer(item.ibuf.slice(..), IndexFormat::Uint32);
                    sp.draw_indexed(0..item.index_count, 0, 0..1);
                }
            }

            // Pass 1: 4x MSAA 3D PBR + 2.5D Cutouts + Additive Sparks -> Resolved HDR + Depth/Velocity MRT
            let hdr_load = if has_shader {
                LoadOp::Load
            } else {
                LoadOp::Clear(Color {
                    r: bg_lin_r,
                    g: bg_lin_g,
                    b: bg_lin_b,
                    a: 1.0,
                })
            };
            let aux_load = if has_shader {
                LoadOp::Load
            } else {
                LoadOp::Clear(Color {
                    r: 80.0,
                    g: 0.0,
                    b: 0.0,
                    a: 0.0,
                })
            };
            let mut rp = encoder.begin_render_pass(&RenderPassDescriptor {
                label: Some("cinema-pbr-msaa4-pass"),
                color_attachments: &[
                    Some(RenderPassColorAttachment {
                        view: &self.hdr_msaa_view,
                        depth_slice: None,
                        resolve_target: Some(&self.hdr_view),
                        ops: Operations {
                            load: hdr_load,
                            store: StoreOp::Discard,
                        },
                    }),
                    Some(RenderPassColorAttachment {
                        view: &self.aux_msaa_view,
                        depth_slice: None,
                        resolve_target: Some(&self.aux_view),
                        ops: Operations {
                            load: aux_load,
                            store: StoreOp::Discard,
                        },
                    }),
                ],
                depth_stencil_attachment: Some(RenderPassDepthStencilAttachment {
                    view: &self.depth_view,
                    depth_ops: Some(Operations {
                        load: LoadOp::Clear(1.0),
                        store: StoreOp::Discard,
                    }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });

            rp.set_bind_group(0, &frame_bg, &[]);
            for item in &gpu_draws {
                match item.blend_mode {
                    DrawBlendMode::Opaque => rp.set_pipeline(&self.pbr_opaque_pipeline),
                    DrawBlendMode::Alpha => rp.set_pipeline(&self.pbr_alpha_pipeline),
                    DrawBlendMode::Additive => rp.set_pipeline(&self.pbr_additive_pipeline),
                }
                rp.set_bind_group(1, &item.bg, &[]);
                rp.set_vertex_buffer(0, item.vbuf.slice(..));
                rp.set_index_buffer(item.ibuf.slice(..), IndexFormat::Uint32);
                rp.draw_indexed(0..item.index_count, 0, 0..1);
            }
        }

        // Resolve combined Cinema Grade (PostFx.grade merged with Scene/Film grade_override)
        let merged_grade_opt = match (&cinema.post_fx.grade, grade_override) {
            (Some(a), Some(b)) => Some(a.merged_with(b)),
            (Some(a), None) => Some(a.clone()),
            (None, Some(b)) => Some(b.clone()),
            (None, None) => None,
        };
        let resolved: ResolvedGrade = match &merged_grade_opt {
            Some(g) => resolve_grade(g)?,
            None => ResolvedGrade::default(),
        };
        let has_explicit_grade = merged_grade_opt.as_ref().is_some_and(|g| g.is_active());

        // Preload `.cube` 3D LUT if requested
        if let Some(ref lp) = resolved.lut_path {
            self.ensure_lut3d(device, queue, assets, lp)?;
        }
        let lut_entry = resolved
            .lut_path
            .as_deref()
            .and_then(|k| self.lut_cache.get(k))
            .unwrap_or(&self.identity_lut);

        // Pass 1.5: Quarter-Res Vizvim Halation / Diffusion / Anamorphic Flare field
        let needs_halo = resolved.halation > 0.001
            || resolved.diffusion > 0.001
            || resolved.anamorphic_flare > 0.001;
        if needs_halo {
            self.encode_halation_field(device, encoder, has_hdr_base);
        }

        // Combine legacy PostFx knobs with ResolvedGrade knobs
        let pfx = &cinema.post_fx;
        let pfx_exp = eval_anim(&pfx.exposure, f, fps) as f32;
        let pfx_con = eval_anim(&pfx.contrast, f, fps) as f32;
        let pfx_sat = eval_anim(&pfx.saturation, f, fps) as f32;
        let pfx_warm = eval_anim(&pfx.warmth, f, fps) as f32;
        let pfx_vig = eval_anim(&pfx.vignette, f, fps) as f32;
        let pfx_grain = eval_anim(&pfx.film_grain, f, fps) as f32;
        let pfx_ca = eval_anim(&pfx.chromatic_aberration, f, fps) as f32;

        let final_exp = pfx_exp * 2.0_f32.powf(resolved.exposure_ev);
        let final_con = if has_3d { pfx_con * resolved.contrast } else { resolved.contrast };
        let final_sat = if has_3d { pfx_sat * resolved.saturation } else { resolved.saturation };
        let final_warm = (if has_3d { pfx_warm + resolved.warmth } else { resolved.warmth }).clamp(-1.0, 1.0);
        let final_vig = if has_explicit_grade && resolved.vignette > 0.0 {
            resolved.vignette.max(pfx_vig)
        } else {
            pfx_vig.max(resolved.vignette)
        };
        // Map legacy PostFx film_grain (0..0.1 -> 0..1) alongside Vizvim dye grain (0..2)
        let final_grain = if resolved.grain > 0.001 {
            resolved.grain * resolved.film_stock.default_grain_mul()
        } else if pfx_grain > 0.0005 {
            (pfx_grain * 14.0).clamp(0.0, 1.8)
        } else {
            0.0
        };
        let final_ca = pfx_ca.max(resolved.chromatic_aberration);
        let final_halo = resolved.halation * resolved.film_stock.default_halo_mul();

        // Pass 2: Optical Post-FX + Vizvim Film + AgX/OpenDRT + CDL + LUT + Vello 2D Overlay
        let [cx0, cx1] = clip_x_norm.unwrap_or([0.0, 1.0]);
        let postfx_u = PostFxUniforms {
            resolution: [
                self.width as f32,
                self.height as f32,
                1.0 / (self.width.max(1) as f32),
                1.0 / (self.height.max(1) as f32),
            ],
            dof_params: [
                cam.focus_distance,
                cam.aperture,
                pfx.dof_max_blur as f32,
                if has_3d && pfx.dof_enabled { 1.0 } else { 0.0 },
            ],
            motion_bloom: [
                if has_3d { eval_anim(&pfx.motion_blur_shutter, f, fps) as f32 } else { 0.0 },
                pfx.bloom_threshold as f32,
                if has_3d { eval_anim(&pfx.bloom_intensity, f, fps) as f32 } else { 0.0 },
                t_sec,
            ],
            grade: [final_exp, final_con, final_sat, final_warm],
            lens: [final_vig, final_grain, final_ca, slice_alpha.clamp(0.0, 1.0)],
            clip_x: [
                cx0,
                cx1,
                if has_hdr_base { 1.0 } else { 0.0 },
                if resolved.grade_vello_overlay { 1.0 } else { 0.0 },
            ],
            modes: [
                if has_3d || has_explicit_grade {
                    resolved.tone_mapper.gpu_id()
                } else {
                    crate::grade::ToneMapper::Linear.gpu_id()
                },
                resolved.film_stock.gpu_id(),
                resolved.video_format.gpu_id(),
                resolved.editorial_style.gpu_id(),
            ],
            film_a: [
                resolved.stock_amount,
                resolved.film_gauge.short_side_um(),
                final_halo,
                resolved.halation_spread,
            ],
            film_b: [
                resolved.diffusion,
                resolved.anamorphic_flare,
                resolved.light_leak,
                resolved.light_leak_origin as f32,
            ],
            film_c: [
                resolved.grain_mono,
                resolved.gate_weave,
                resolved.lamp_flicker,
                resolved.film_age,
            ],
            grade_extra: [
                resolved.vibrance,
                resolved.tint,
                resolved.split_balance,
                resolved.aspect_matte.target_aspect(),
            ],
            cdl_lift: [
                resolved.lift[0],
                resolved.lift[1],
                resolved.lift[2],
                resolved.video_amount,
            ],
            cdl_gamma: [
                resolved.gamma[0],
                resolved.gamma[1],
                resolved.gamma[2],
                resolved.editorial_amount,
            ],
            cdl_gain: [
                resolved.gain[0],
                resolved.gain[1],
                resolved.gain[2],
                if resolved.lut_path.is_some() { resolved.lut_intensity } else { 0.0 },
            ],
            shadow_tint: [
                resolved.shadow_tint[0],
                resolved.shadow_tint[1],
                resolved.shadow_tint[2],
                lut_entry.size as f32,
            ],
            highlight_tint: [
                resolved.highlight_tint[0],
                resolved.highlight_tint[1],
                resolved.highlight_tint[2],
                frame_u32 as f32,
            ],
            anamorphic_tint: [
                resolved.anamorphic_tint[0],
                resolved.anamorphic_tint[1],
                resolved.anamorphic_tint[2],
                if has_3d { pfx.ssao_strength.clamp(0.0, 1.5) as f32 } else { 0.0 },
            ],
            lut_domain_min: [
                lut_entry.domain_min[0],
                lut_entry.domain_min[1],
                lut_entry.domain_min[2],
                pfx.ssao_radius.clamp(0.06, 2.0) as f32,
            ],
            lut_domain_max: [
                lut_entry.domain_max[0],
                lut_entry.domain_max[1],
                lut_entry.domain_max[2],
                0.0,
            ],
        };

        let pfx_buf = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("cinema-postfx-ubo"),
            contents: bytemuck::bytes_of(&postfx_u),
            usage: BufferUsages::UNIFORM,
        });
        let pfx_bg = device.create_bind_group(&BindGroupDescriptor {
            label: Some("cinema-postfx-bg"),
            layout: &self.postfx_bgl,
            entries: &[
                BindGroupEntry {
                    binding: 0,
                    resource: pfx_buf.as_entire_binding(),
                },
                BindGroupEntry {
                    binding: 1,
                    resource: BindingResource::TextureView(&self.hdr_view),
                },
                BindGroupEntry {
                    binding: 2,
                    resource: BindingResource::TextureView(&self.aux_view),
                },
                BindGroupEntry {
                    binding: 3,
                    resource: BindingResource::TextureView(&self.vello_view),
                },
                BindGroupEntry {
                    binding: 4,
                    resource: BindingResource::Sampler(&self.linear_sampler),
                },
                BindGroupEntry {
                    binding: 5,
                    resource: BindingResource::TextureView(&self.halo_near_view),
                },
                BindGroupEntry {
                    binding: 6,
                    resource: BindingResource::TextureView(&self.halo_far_view),
                },
                BindGroupEntry {
                    binding: 7,
                    resource: BindingResource::TextureView(&lut_entry.view),
                },
            ],
        });

        {
            let target_view = match target {
                CinemaRenderTarget::External(v) => v,
                CinemaRenderTarget::TransitionA => &self.trans_a_view,
                CinemaRenderTarget::TransitionB => &self.trans_b_view,
            };
            let load_op = if clear_target {
                LoadOp::Clear(Color::BLACK)
            } else {
                LoadOp::Load
            };
            let mut rp = encoder.begin_render_pass(&RenderPassDescriptor {
                label: Some("cinema-postfx-pass"),
                color_attachments: &[Some(RenderPassColorAttachment {
                    view: target_view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: Operations {
                        load: load_op,
                        store: StoreOp::Store,
                    },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            rp.set_pipeline(&self.postfx_pipeline);
            rp.set_bind_group(0, &pfx_bg, &[]);
            rp.draw(0..3, 0..1);
        }

        Ok(())
    }
}

fn upload_lut3d_texture(
    device: &Device,
    queue: &Queue,
    label: &str,
    lut: &CubeLut3D,
) -> GpuLut3DEntry {
    let n = lut.size;
    let size = Extent3d {
        width: n,
        height: n,
        depth_or_array_layers: n,
    };
    let texture = device.create_texture(&TextureDescriptor {
        label: Some(label),
        size,
        mip_level_count: 1,
        sample_count: 1,
        dimension: TextureDimension::D3,
        format: TextureFormat::Rgba32Float,
        usage: TextureUsages::TEXTURE_BINDING | TextureUsages::COPY_DST,
        view_formats: &[],
    });
    queue.write_texture(
        TexelCopyTextureInfo {
            texture: &texture,
            mip_level: 0,
            origin: Origin3d::ZERO,
            aspect: TextureAspect::All,
        },
        bytemuck::cast_slice(&lut.rgba_f32),
        TexelCopyBufferLayout {
            offset: 0,
            bytes_per_row: Some(n * 16),
            rows_per_image: Some(n),
        },
        size,
    );
    let view = texture.create_view(&TextureViewDescriptor {
        dimension: Some(TextureViewDimension::D3),
        ..Default::default()
    });
    GpuLut3DEntry {
        _texture: texture,
        view,
        size: n,
        domain_min: lut.domain_min,
        domain_max: lut.domain_max,
    }
}

fn upload_rgba_texture(
    device: &Device,
    queue: &Queue,
    label: &str,
    img: &DecodedImage,
) -> GpuTextureEntry {
    let size = Extent3d {
        width: img.width,
        height: img.height,
        depth_or_array_layers: 1,
    };
    let texture = device.create_texture(&TextureDescriptor {
        label: Some(label),
        size,
        mip_level_count: 1,
        sample_count: 1,
        dimension: TextureDimension::D2,
        format: TextureFormat::Rgba8Unorm,
        usage: TextureUsages::TEXTURE_BINDING | TextureUsages::COPY_DST,
        view_formats: &[],
    });
    queue.write_texture(
        TexelCopyTextureInfo {
            texture: &texture,
            mip_level: 0,
            origin: Origin3d::ZERO,
            aspect: TextureAspect::All,
        },
        &img.rgba,
        TexelCopyBufferLayout {
            offset: 0,
            bytes_per_row: Some(img.width * 4),
            rows_per_image: Some(img.height),
        },
        size,
    );
    let has_alpha = img.rgba.chunks_exact(4).any(|px| px[3] < 252);
    let view = texture.create_view(&TextureViewDescriptor::default());
    GpuTextureEntry {
        _texture: texture,
        view,
        width: img.width,
        height: img.height,
        has_alpha,
        is_hdr_float: false,
    }
}

fn upload_hdr_rgba16f_texture(
    device: &Device,
    queue: &Queue,
    label: &str,
    hdr: &DecodedHdrImage,
) -> GpuTextureEntry {
    let size = Extent3d {
        width: hdr.width,
        height: hdr.height,
        depth_or_array_layers: 1,
    };
    let texture = device.create_texture(&TextureDescriptor {
        label: Some(label),
        size,
        mip_level_count: 1,
        sample_count: 1,
        dimension: TextureDimension::D2,
        format: TextureFormat::Rgba16Float,
        usage: TextureUsages::TEXTURE_BINDING | TextureUsages::COPY_DST,
        view_formats: &[],
    });
    let f16_bytes = hdr.to_rgba16f_bytes();
    queue.write_texture(
        TexelCopyTextureInfo {
            texture: &texture,
            mip_level: 0,
            origin: Origin3d::ZERO,
            aspect: TextureAspect::All,
        },
        &f16_bytes,
        TexelCopyBufferLayout {
            offset: 0,
            bytes_per_row: Some(hdr.width * 8),
            rows_per_image: Some(hdr.height),
        },
        size,
    );
    let view = texture.create_view(&TextureViewDescriptor::default());
    GpuTextureEntry {
        _texture: texture,
        view,
        width: hdr.width,
        height: hdr.height,
        has_alpha: false,
        is_hdr_float: true,
    }
}

/// Fast headless Vulkan single-frame GPU preview renderer for any GLSL ES 3.00 / Shadertoy / WGSL
/// shader (+ optional Vizvim Film Grade look), bypassing Vello init for sub-200ms previews.
pub fn render_shader_still_png(
    cfg: &ShaderLayerConfig,
    width: u32,
    height: u32,
    time_sec: f64,
    grade: Option<&CinemaGradeConfig>,
    assets: &mut AssetLibrary,
    out_png: &Path,
) -> Result<ShaderRenderReport> {
    if width == 0 || height == 0 {
        anyhow::bail!("render_shader_still_png requires positive width and height");
    }
    let total_start = Instant::now();
    let source = resolve_shader_source(cfg, assets)?;

    let mut instance_desc = InstanceDescriptor::new_without_display_handle();
    instance_desc.backends = Backends::VULKAN;
    let instance = Instance::new(instance_desc);
    let adapter = pollster::block_on(instance.request_adapter(&RequestAdapterOptions {
        power_preference: PowerPreference::HighPerformance,
        compatible_surface: None,
        force_fallback_adapter: false,
        ..Default::default()
    }))
    .map_err(|e| anyhow!("Failed to acquire headless Vulkan GPU adapter: {e:?}"))?;
    let info = adapter.get_info();
    let adapter_name = info.name.clone();
    let adapter_backend = format!("{:?}", info.backend);

    let (device, queue) = pollster::block_on(adapter.request_device(&DeviceDescriptor {
        label: Some("vello-motion-shader-preview-device"),
        ..Default::default()
    }))
    .context("Failed to request headless wgpu Device for shader preview")?;

    let mut cinema_pipe = CinemaGpuPipeline::new(&device, &queue, width, height)?;

    // Compile shader first so compile_ms is cleanly measured & reported
    let compile_start = Instant::now();
    let cache_key = cinema_pipe.ensure_shader_pipeline(&device, &source, cfg.y_flip)?;
    let compile_ms = compile_start.elapsed().as_secs_f64() * 1000.0;
    let (dialect, uniforms, uses_channels) = {
        let entry = cinema_pipe
            .shader_cache
            .get(&cache_key)
            .expect("compiled shader present");
        (
            entry.program.dialect,
            entry.program.uniforms.clone(),
            entry.program.uses_channels,
        )
    };

    let render_start = Instant::now();
    let out_tex = device.create_texture(&TextureDescriptor {
        label: Some("shader-preview-out-rgba8"),
        size: Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: TextureDimension::D2,
        format: TextureFormat::Rgba8Unorm,
        usage: TextureUsages::RENDER_ATTACHMENT | TextureUsages::COPY_SRC,
        view_formats: &[],
    });
    let out_view = out_tex.create_view(&TextureViewDescriptor::default());

    let unpadded_bpr = width
        .checked_mul(4)
        .context("Shader preview width overflowed u32")?;
    let align = wgpu::COPY_BYTES_PER_ROW_ALIGNMENT;
    let padded_bpr = unpadded_bpr.div_ceil(align) * align;
    let staging = device.create_buffer(&BufferDescriptor {
        label: Some("shader-preview-staging"),
        size: (padded_bpr as u64) * (height as u64),
        usage: BufferUsages::COPY_DST | BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });

    let mut encoder = device.create_command_encoder(&CommandEncoderDescriptor {
        label: Some("shader-preview-encoder"),
    });

    // Clear Vello overlay target to transparent so pure shader (+ grade) renders cleanly
    {
        let _clear_vello = encoder.begin_render_pass(&RenderPassDescriptor {
            label: Some("shader-preview-clear-vello"),
            color_attachments: &[Some(RenderPassColorAttachment {
                view: cinema_pipe.vello_overlay_view(),
                depth_slice: None,
                resolve_target: None,
                ops: Operations {
                    load: LoadOp::Clear(Color::TRANSPARENT),
                    store: StoreOp::Store,
                },
            })],
            depth_stencil_attachment: None,
            timestamp_writes: None,
            occlusion_query_set: None,
            multiview_mask: None,
        });
    }

    let neutral_cinema = CinemaConfig {
        post_fx: crate::cinema3d::PostFxConfig {
            dof_enabled: false,
            dof_max_blur: 0.0,
            motion_blur_shutter: crate::ir::AnimValue::Constant(0.0),
            bloom_threshold: 10.0,
            bloom_intensity: crate::ir::AnimValue::Constant(0.0),
            vignette: crate::ir::AnimValue::Constant(0.0),
            film_grain: crate::ir::AnimValue::Constant(0.0),
            exposure: crate::ir::AnimValue::Constant(1.0),
            contrast: crate::ir::AnimValue::Constant(1.0),
            saturation: crate::ir::AnimValue::Constant(1.0),
            warmth: crate::ir::AnimValue::Constant(0.0),
            chromatic_aberration: crate::ir::AnimValue::Constant(0.0),
            ssao_strength: 0.0,
            ssao_radius: 0.28,
            grade: None,
        },
        ..CinemaConfig::default()
    };

    let frame_idx = (time_sec.max(0.0) * 30.0).round() as u32;
    cinema_pipe.render_cinema_pass_with_shader(
        &device,
        &queue,
        &mut encoder,
        &neutral_cinema,
        false,
        Some(cfg),
        grade,
        assets,
        frame_idx,
        30.0,
        Some(time_sec),
        vello::peniko::Color::from_rgba8(0, 0, 0, 255),
        CinemaRenderTarget::External(&out_view),
        true,
        1.0,
        None,
    )?;

    encoder.copy_texture_to_buffer(
        TexelCopyTextureInfo {
            texture: &out_tex,
            mip_level: 0,
            origin: Origin3d::ZERO,
            aspect: TextureAspect::All,
        },
        TexelCopyBufferInfo {
            buffer: &staging,
            layout: TexelCopyBufferLayout {
                offset: 0,
                bytes_per_row: Some(padded_bpr),
                rows_per_image: Some(height),
            },
        },
        Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        },
    );

    queue.submit(Some(encoder.finish()));

    let (tx, rx) = std::sync::mpsc::channel();
    staging.slice(..).map_async(MapMode::Read, move |res| {
        let _ = tx.send(res);
    });
    let _ = device.poll(PollType::wait_indefinitely());
    rx.recv()
        .context("Shader preview staging channel closed")?
        .context("Shader preview staging map failed")?;

    let mut rgba_buf = vec![0u8; (unpadded_bpr as usize) * (height as usize)];
    {
        let slice = staging.slice(..);
        let mapped = slice
            .get_mapped_range()
            .map_err(|e| anyhow!("Failed getting mapped shader preview range: {e:?}"))?;
        let padded = padded_bpr as usize;
        let unpadded = unpadded_bpr as usize;
        let h = height as usize;
        if padded == unpadded {
            rgba_buf.copy_from_slice(&mapped[..unpadded * h]);
        } else {
            for row in 0..h {
                rgba_buf[row * unpadded..(row + 1) * unpadded]
                    .copy_from_slice(&mapped[row * padded..row * padded + unpadded]);
            }
        }
    }
    staging.unmap();
    let render_ms = render_start.elapsed().as_secs_f64() * 1000.0;

    crate::output::write_png_rgba(out_png, width, height, &rgba_buf)?;
    let total_ms = total_start.elapsed().as_secs_f64() * 1000.0;

    Ok(ShaderRenderReport {
        adapter_name,
        adapter_backend,
        width,
        height,
        time_sec,
        dialect,
        uniforms,
        uses_channels,
        compile_ms,
        render_ms,
        total_ms,
        out_png: out_png.to_path_buf(),
    })
}
