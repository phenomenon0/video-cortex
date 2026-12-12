// Key-light 2048x2048 Shadow Map Pass (with alpha-cutout discard for 2.5D silhouettes)

struct FrameUniforms {
    view: mat4x4<f32>,
    view_proj: mat4x4<f32>,
    prev_view_proj: mat4x4<f32>,
    light_view_proj: mat4x4<f32>,
    camera_pos: vec4<f32>,
    ambient: vec4<f32>,
    fog: vec4<f32>,
    env_params: vec4<f32>,
    light_pos: array<vec4<f32>, 4>,
    light_col: array<vec4<f32>, 4>,
};

struct ObjectUniforms {
    model: mat4x4<f32>,
    prev_model: mat4x4<f32>,
    base_color: vec4<f32>,
    emissive: vec4<f32>,
    rim: vec4<f32>,
    params: vec4<f32>,
    extra: vec4<f32>,
};

@group(0) @binding(0) var<uniform> frame_u: FrameUniforms;
@group(1) @binding(0) var<uniform> obj_u: ObjectUniforms;
@group(1) @binding(1) var albedo_tex: texture_2d<f32>;
@group(1) @binding(2) var albedo_sampler: sampler;

struct VertexIn {
    @location(0) pos: vec3<f32>,
    @location(1) normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
};

struct ShadowOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_shadow(in: VertexIn) -> ShadowOut {
    var out: ShadowOut;
    let wp = obj_u.model * vec4<f32>(in.pos, 1.0);
    out.clip_pos = frame_u.light_view_proj * wp;
    out.uv = in.uv;
    return out;
}

@fragment
fn fs_shadow(in: ShadowOut) {
    let tex = textureSample(albedo_tex, albedo_sampler, in.uv);
    let alpha = tex.a * obj_u.base_color.a * obj_u.params.w;
    if (alpha < 0.15) {
        discard;
    }
}
