// Headless 3D PBR + 2.5D Archival Cutout Shader with MRT Depth & Motion Vectors

struct FrameUniforms {
    view: mat4x4<f32>,
    view_proj: mat4x4<f32>,
    prev_view_proj: mat4x4<f32>,
    camera_pos: vec4<f32>,       // xyz = eye, w = unused
    ambient: vec4<f32>,          // rgb = ambient color, a = ambient strength
    fog: vec4<f32>,              // rgb = fog color, a = fog density
    light_pos: array<vec4<f32>, 4>,   // xyz = pos/dir, w = 1.0 if directional else 0.0
    light_col: array<vec4<f32>, 4>,   // rgb = color, a = intensity
};

struct ObjectUniforms {
    model: mat4x4<f32>,
    prev_model: mat4x4<f32>,
    base_color: vec4<f32>,       // rgba
    emissive: vec4<f32>,         // rgb = emissive color, a = emissive strength
    rim: vec4<f32>,              // rgb = rim color, a = rim strength
    params: vec4<f32>,           // x = metallic, y = roughness, z = unlit (0/1), w = opacity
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

struct VertexOut {
    @builtin(position) clip_pos: vec4<f32>,
    @location(0) world_pos: vec3<f32>,
    @location(1) world_normal: vec3<f32>,
    @location(2) uv: vec2<f32>,
    @location(3) view_depth: f32,
    @location(4) curr_clip: vec4<f32>,
    @location(5) prev_clip: vec4<f32>,
};

struct FragOut {
    @location(0) hdr_color: vec4<f32>,
    @location(1) gbuf_aux: vec4<f32>, // r = linear view depth, g = vel_x, b = vel_y, a = emissive_luma
};

@vertex
fn vs_main(in: VertexIn) -> VertexOut {
    var out: VertexOut;
    let wp = obj_u.model * vec4<f32>(in.pos, 1.0);
    let prev_wp = obj_u.prev_model * vec4<f32>(in.pos, 1.0);
    let vp = frame_u.view * wp;
    let curr_clip = frame_u.view_proj * wp;
    let prev_clip = frame_u.prev_view_proj * prev_wp;

    out.clip_pos = curr_clip;
    out.world_pos = wp.xyz;
    // Exact 3x3 cofactor (inverse-transpose) normal transform for non-uniform scale safety
    let c0 = obj_u.model[0].xyz;
    let c1 = obj_u.model[1].xyz;
    let c2 = obj_u.model[2].xyz;
    let n_mat = mat3x3<f32>(cross(c1, c2), cross(c2, c0), cross(c0, c1));
    let raw_n = n_mat * in.normal;
    let n_len = length(raw_n);
    out.world_normal = select(vec3<f32>(0.0, 0.0, 1.0), raw_n / n_len, n_len > 1e-6);
    out.uv = in.uv;
    out.view_depth = max(-vp.z, 0.05);
    out.curr_clip = curr_clip;
    out.prev_clip = prev_clip;
    return out;
}

const PI: f32 = 3.14159265359;

fn distribution_ggx(n_dot_h: f32, roughness: f32) -> f32 {
    let a = roughness * roughness;
    let a2 = a * a;
    let denom = n_dot_h * n_dot_h * (a2 - 1.0) + 1.0;
    return a2 / max(PI * denom * denom, 0.0001);
}

fn geometry_schlick_ggx(n_dot_v: f32, roughness: f32) -> f32 {
    let r = roughness + 1.0;
    let k = (r * r) / 8.0;
    return n_dot_v / max(n_dot_v * (1.0 - k) + k, 0.0001);
}

fn fresnel_schlick(cos_theta: f32, f0: vec3<f32>) -> vec3<f32> {
    return f0 + (vec3<f32>(1.0) - f0) * pow(clamp(1.0 - cos_theta, 0.0, 1.0), 5.0);
}

@fragment
fn fs_main(in: VertexOut, @builtin(front_facing) is_front: bool) -> FragOut {
    let tex = textureSample(albedo_tex, albedo_sampler, in.uv);
    let alpha = tex.a * obj_u.base_color.a * obj_u.params.w;
    if (alpha < 0.02) {
        discard;
    }

    // sRGB -> linear approximation for albedo
    let albedo = pow(max(tex.rgb * obj_u.base_color.rgb, vec3<f32>(0.0)), vec3<f32>(2.2));
    var n = normalize(in.world_normal);
    if (!is_front) {
        n = -n;
    }
    let v = normalize(frame_u.camera_pos.xyz - in.world_pos);
    let n_dot_v = max(dot(n, v), 0.001);

    let metallic = clamp(obj_u.params.x, 0.0, 1.0);
    let roughness = clamp(obj_u.params.y, 0.06, 1.0);
    let is_unlit = obj_u.params.z > 0.5;

    var color: vec3<f32>;
    if (is_unlit) {
        color = albedo;
    } else {
        let f0 = mix(vec3<f32>(0.04), albedo, metallic);
        var lo = vec3<f32>(0.0);

        for (var i = 0u; i < 4u; i = i + 1u) {
            let intensity = frame_u.light_col[i].a;
            if (intensity <= 0.0001) {
                continue;
            }
            var l: vec3<f32>;
            var attenuation: f32 = 1.0;
            if (frame_u.light_pos[i].w > 0.5) {
                l = normalize(frame_u.light_pos[i].xyz);
            } else {
                let delta = frame_u.light_pos[i].xyz - in.world_pos;
                let dist = max(length(delta), 0.15);
                l = delta / dist;
                attenuation = 1.0 / (1.0 + 0.045 * dist + 0.012 * dist * dist);
            }

            let h = normalize(v + l);
            let n_dot_l = max(dot(n, l), 0.0);
            let n_dot_h = max(dot(n, h), 0.0);
            let h_dot_v = max(dot(h, v), 0.0);

            let ndf = distribution_ggx(n_dot_h, roughness);
            let g = geometry_schlick_ggx(n_dot_v, roughness) * geometry_schlick_ggx(n_dot_l, roughness);
            let f = fresnel_schlick(h_dot_v, f0);

            let spec = (ndf * g * f) / max(4.0 * n_dot_v * n_dot_l, 0.001);
            let kd = (vec3<f32>(1.0) - f) * (1.0 - metallic);
            let radiance = frame_u.light_col[i].rgb * intensity * attenuation;
            lo = lo + (kd * albedo / PI + spec) * radiance * n_dot_l;
        }

        // Subtle hemisphere studio ambient + metallic studio reflection hint
        let hemi = mix(vec3<f32>(0.25, 0.22, 0.24), vec3<f32>(1.0, 0.96, 0.90), clamp(n.y * 0.5 + 0.5, 0.0, 1.0));
        let amb = frame_u.ambient.rgb * frame_u.ambient.a * hemi * albedo;
        let refl = reflect(-v, n);
        let env_spec = mix(vec3<f32>(0.03, 0.03, 0.04), vec3<f32>(0.36, 0.28, 0.20), pow(clamp(refl.y * 0.5 + 0.5, 0.0, 1.0), 2.0));
        let metal_env = env_spec * mix(vec3<f32>(0.04), albedo, metallic) * (1.0 - roughness * 0.75) * 0.65;
        color = amb + lo + metal_env;
    }

    // Cinematic Fresnel rim light (separates dark silhouettes & metallic edges)
    if (obj_u.rim.a > 0.001) {
        let fres = pow(1.0 - n_dot_v, 2.8);
        color = color + obj_u.rim.rgb * fres * obj_u.rim.a;
    }

    // HDR Emissive (glowing neon, hot clutch plate, embers)
    let em = obj_u.emissive.rgb * obj_u.emissive.a;
    color = color + em;

    // Optional atmospheric distance fog
    if (frame_u.fog.a > 0.0001) {
        let fog_f = 1.0 - exp(-in.view_depth * frame_u.fog.a);
        let fog_lin = pow(max(frame_u.fog.rgb, vec3<f32>(0.0)), vec3<f32>(2.2));
        color = mix(color, fog_lin, clamp(fog_f, 0.0, 0.92));
    }

    // Screen-space UV velocity vector for shutter motion blur (guard near-plane w <= 0.05)
    var vel_uv = vec2<f32>(0.0, 0.0);
    if (in.curr_clip.w > 0.05 && in.prev_clip.w > 0.05) {
        let curr_ndc = in.curr_clip.xy / in.curr_clip.w;
        let prev_ndc = in.prev_clip.xy / in.prev_clip.w;
        vel_uv = (curr_ndc - prev_ndc) * vec2<f32>(0.5, -0.5);
    }
    let em_luma = dot(em, vec3<f32>(0.2126, 0.7152, 0.0722));

    var out: FragOut;
    out.hdr_color = vec4<f32>(color, alpha);
    out.gbuf_aux = vec4<f32>(in.view_depth, vel_uv.x, vel_uv.y, em_luma);
    return out;
}
