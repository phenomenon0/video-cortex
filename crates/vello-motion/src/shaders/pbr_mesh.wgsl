// Headless 3D Cinema PBR + 2.5D Archival Cutout Shader
// Features: 2048x2048 9-tap PCF Shadow Map, Normal & Metallic-Roughness-AO Maps,
// Multi-Lobe Cinema Studio HDR IBL, Ground Contact AO, Volumetric Light Haze & Dust,
// and MRT Linear Depth + Motion Vectors for Optical Post-FX.

struct FrameUniforms {
    view: mat4x4<f32>,
    view_proj: mat4x4<f32>,
    prev_view_proj: mat4x4<f32>,
    light_view_proj: mat4x4<f32>,
    camera_pos: vec4<f32>,       // xyz = eye, w = 1.0
    ambient: vec4<f32>,          // rgb = ambient color, a = ambient strength
    fog: vec4<f32>,              // rgb = fog color, a = fog density
    env_params: vec4<f32>,       // x = shadow_strength, y = ibl_strength, z = volumetric_strength, w = env_hdri_mode (0=studio, 1=8bit, 2=linear_f16_hdr)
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
    extra: vec4<f32>,            // x = has_normal_map (0/1), y = has_mr_map (0/1), z = receive_shadow (0/1), w = normal_scale
};

@group(0) @binding(0) var<uniform> frame_u: FrameUniforms;
@group(0) @binding(1) var shadow_tex: texture_depth_2d;
@group(0) @binding(2) var shadow_sampler: sampler_comparison;
@group(0) @binding(3) var env_tex: texture_2d<f32>;
@group(0) @binding(4) var env_sampler: sampler;

@group(1) @binding(0) var<uniform> obj_u: ObjectUniforms;
@group(1) @binding(1) var albedo_tex: texture_2d<f32>;
@group(1) @binding(2) var albedo_sampler: sampler;
@group(1) @binding(3) var normal_tex: texture_2d<f32>;
@group(1) @binding(4) var mr_tex: texture_2d<f32>;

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

fn fresnel_schlick_roughness(cos_theta: f32, f0: vec3<f32>, roughness: f32) -> vec3<f32> {
    return f0 + (max(vec3<f32>(1.0 - roughness), f0) - f0) * pow(clamp(1.0 - cos_theta, 0.0, 1.0), 5.0);
}

// Screen-space cotangent-frame normal perturbation (MikkTSpace-equivalent without extra vertex tangents)
fn perturb_normal(n: vec3<f32>, world_pos: vec3<f32>, uv: vec2<f32>, map_n: vec3<f32>) -> vec3<f32> {
    let dp1 = dpdx(world_pos);
    let dp2 = dpdy(world_pos);
    let duv1 = dpdx(uv);
    let duv2 = dpdy(uv);

    let dp2perp = cross(dp2, n);
    let dp1perp = cross(n, dp1);
    let t = dp2perp * duv1.x + dp1perp * duv2.x;
    let b = dp2perp * duv1.y + dp1perp * duv2.y;

    let max_len = max(dot(t, t), dot(b, b));
    if (max_len < 1e-10) {
        return n;
    }
    let invmax = inverseSqrt(max_len);
    let tbn = mat3x3<f32>(t * invmax, b * invmax, n);
    return normalize(tbn * map_n);
}

// Analytical Multi-Lobe Cinema Workshop / Studio HDR IBL
fn eval_studio_ibl(dir: vec3<f32>, roughness: f32) -> vec3<f32> {
    let d = normalize(dir);
    let up = clamp(d.y * 0.5 + 0.5, 0.0, 1.0);
    // Warm overhead rafters/sky vs dark oiled workshop floor bounce
    let floor_col = vec3<f32>(0.06, 0.045, 0.035);
    let wall_col = vec3<f32>(0.11, 0.10, 0.11);
    let ceiling_col = vec3<f32>(0.24, 0.21, 0.18);
    var env = mix(floor_col, wall_col, smoothstep(0.0, 0.48, up));
    env = mix(env, ceiling_col, smoothstep(0.45, 1.0, up));

    // Roughness controls highlight sharpness of studio softboxes
    let exp_sharp = mix(42.0, 3.0, roughness * roughness);

    // Softbox 1: Warm tungsten overhead key panel (upper right-front)
    let key_dir = normalize(vec3<f32>(0.55, 0.72, 0.42));
    let key_lobe = pow(max(dot(d, key_dir), 0.0), exp_sharp);
    env = env + vec3<f32>(1.55, 1.18, 0.78) * key_lobe * mix(1.3, 0.35, roughness);

    // Softbox 2: Cool steel cinema window / rim bounce (upper left-back)
    let rim_dir = normalize(vec3<f32>(-0.72, 0.38, -0.58));
    let rim_lobe = pow(max(dot(d, rim_dir), 0.0), exp_sharp * 0.75);
    env = env + vec3<f32>(0.52, 0.72, 1.05) * rim_lobe * mix(0.95, 0.28, roughness);

    // Softbox 3: Subtle warm horizontal strip reflection (gives machined metal cylindrical gleam)
    let strip = exp(-abs(d.y - 0.12) * mix(18.0, 3.5, roughness)) * smoothstep(-0.2, 0.8, d.z);
    env = env + vec3<f32>(0.42, 0.35, 0.28) * strip * mix(0.65, 0.15, roughness);

    return env;
}

// Equirectangular HDRI / Studio Environment Map lookup with roughness-filtered 5-tap blur & HDR shoulder boost
fn sample_env_hdri_raw(uv: vec2<f32>) -> vec3<f32> {
    let s = textureSampleLevel(env_tex, env_sampler, vec2<f32>(fract(uv.x), clamp(uv.y, 0.002, 0.998)), 0.0).rgb;
    if (frame_u.env_params.w > 1.5) {
        return max(s, vec3<f32>(0.0));
    }
    let lin = pow(max(s, vec3<f32>(0.0)), vec3<f32>(2.2));
    let luma = dot(lin, vec3<f32>(0.2126, 0.7152, 0.0722));
    // Reconstruct bright HDR specular softbox energy from 8-bit equirectangular highlights
    return lin * (1.0 + 2.6 * pow(clamp(luma, 0.0, 1.0), 2.1));
}

fn eval_env_ibl(dir: vec3<f32>, roughness: f32) -> vec3<f32> {
    if (frame_u.env_params.w < 0.5) {
        return eval_studio_ibl(dir, roughness);
    }
    let d = normalize(dir);
    let u = atan2(d.z, d.x) / (2.0 * PI) + 0.5;
    let v = acos(clamp(d.y, -1.0, 1.0)) / PI;
    let base_uv = vec2<f32>(u, v);
    let r2 = roughness * roughness;
    let spread = r2 * 0.13;
    var acc = sample_env_hdri_raw(base_uv) * 0.36;
    if (spread > 0.002) {
        acc = acc + sample_env_hdri_raw(base_uv + vec2<f32>(spread, spread * 0.5)) * 0.16;
        acc = acc + sample_env_hdri_raw(base_uv + vec2<f32>(-spread, spread * 0.5)) * 0.16;
        acc = acc + sample_env_hdri_raw(base_uv + vec2<f32>(spread * 0.65, -spread * 0.65)) * 0.16;
        acc = acc + sample_env_hdri_raw(base_uv + vec2<f32>(-spread * 0.65, -spread * 0.65)) * 0.16;
    } else {
        acc = acc / 0.36;
    }
    return acc;
}

// 9-tap PCF soft shadow lookup from 2048x2048 key-light shadow map
fn sample_shadow_pcf(world_pos: vec3<f32>, world_n: vec3<f32>, key_dir: vec3<f32>) -> f32 {
    let ndotl = max(dot(world_n, key_dir), 0.0);
    let bias_n = mix(0.032, 0.008, ndotl);
    let biased_pos = world_pos + world_n * bias_n;
    let light_clip = frame_u.light_view_proj * vec4<f32>(biased_pos, 1.0);
    if (light_clip.w <= 0.0001) {
        return 1.0;
    }
    let ndc = light_clip.xyz / light_clip.w;
    let uv = vec2<f32>(ndc.x * 0.5 + 0.5, -ndc.y * 0.5 + 0.5);
    let depth = ndc.z;

    if (uv.x < 0.005 || uv.x > 0.995 || uv.y < 0.005 || uv.y > 0.995 || depth <= 0.0 || depth >= 1.0) {
        return 1.0;
    }

    let texel = vec2<f32>(1.0 / 2048.0, 1.0 / 2048.0);
    let r = 1.65; // soft cinema penumbra radius
    var sum = 0.0;
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(-r, -r) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(0.0, -r) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(r, -r) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(-r, 0.0) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(r, 0.0) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(-r, r) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(0.0, r) * texel, depth - 0.0012);
    sum = sum + textureSampleCompareLevel(shadow_tex, shadow_sampler, uv + vec2<f32>(r, r) * texel, depth - 0.0012);
    return sum / 9.0;
}

@fragment
fn fs_main(in: VertexOut, @builtin(front_facing) is_front: bool) -> FragOut {
    let tex = textureSample(albedo_tex, albedo_sampler, in.uv);
    let alpha = tex.a * obj_u.base_color.a * obj_u.params.w;
    if (alpha < 0.02) {
        discard;
    }

    // sRGB -> linear albedo
    let albedo = pow(max(tex.rgb * obj_u.base_color.rgb, vec3<f32>(0.0)), vec3<f32>(2.2));
    var geom_n = normalize(in.world_normal);
    if (!is_front) {
        geom_n = -geom_n;
    }

    var n = geom_n;
    if (obj_u.extra.x > 0.5) {
        let nmap = textureSample(normal_tex, albedo_sampler, in.uv).xyz * 2.0 - vec3<f32>(1.0);
        let nscale = max(obj_u.extra.w, 0.25);
        let scaled = normalize(vec3<f32>(nmap.xy * nscale, max(nmap.z, 0.1)));
        n = perturb_normal(geom_n, in.world_pos, in.uv, scaled);
    }

    let v = normalize(frame_u.camera_pos.xyz - in.world_pos);
    let n_dot_v = max(dot(n, v), 0.001);

    var metallic = clamp(obj_u.params.x, 0.0, 1.0);
    var roughness = clamp(obj_u.params.y, 0.06, 1.0);
    var tex_ao = 1.0;
    if (obj_u.extra.y > 0.5) {
        // glTF 2.0 metallicRoughnessTexture: G = roughness, B = metallic, R = ambient occlusion (ORM convention)
        let mr = textureSample(mr_tex, albedo_sampler, in.uv);
        roughness = clamp(roughness * mr.g, 0.05, 1.0);
        metallic = clamp(metallic * mr.b, 0.0, 1.0);
        // Many glTF MR maps set R=1.0; ORM maps encode crevice AO in R
        tex_ao = mix(1.0, clamp(mr.r, 0.15, 1.0), 0.85);
    }

    let is_unlit = obj_u.params.z > 0.5;

    var color: vec3<f32>;
    if (is_unlit) {
        color = albedo;
    } else {
        let f0 = mix(vec3<f32>(0.04), albedo, metallic);
        var lo = vec3<f32>(0.0);

        // Compute primary key-light direction for shadow map lookup
        var key_l: vec3<f32>;
        if (frame_u.light_pos[0].w > 0.5) {
            key_l = normalize(frame_u.light_pos[0].xyz);
        } else {
            key_l = normalize(frame_u.light_pos[0].xyz - in.world_pos);
        }
        var shadow_vis = 1.0;
        if (obj_u.extra.z > 0.5 && frame_u.env_params.x > 0.001) {
            let pcf = sample_shadow_pcf(in.world_pos, geom_n, key_l);
            shadow_vis = mix(1.0, pcf, clamp(frame_u.env_params.x, 0.0, 1.0));
        }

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
                attenuation = 1.0 / (1.0 + 0.038 * dist + 0.010 * dist * dist);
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
            let vis = select(1.0, shadow_vis, i == 0u);
            lo = lo + (kd * albedo / PI + spec) * radiance * n_dot_l * vis;
        }

        // Cinema Studio Multi-Lobe OR Equirectangular HDRI IBL (Diffuse Irradiance + GGX Specular Reflections)
        let ibl_str = max(frame_u.env_params.y, 0.0);
        let f_ibl = fresnel_schlick_roughness(n_dot_v, f0, roughness);
        let kd_ibl = (vec3<f32>(1.0) - f_ibl) * (1.0 - metallic);
        let irradiance = eval_env_ibl(n, 0.92);
        let diffuse_ibl = irradiance * albedo * kd_ibl * frame_u.ambient.rgb * (frame_u.ambient.a * 1.45 + 0.35);

        let refl = reflect(-v, n);
        let prefiltered = eval_env_ibl(refl, roughness);
        // Crisp specular reflection on polished metals & varnished wood/paint
        let env_brdf_scale = mix(1.0, 0.32, roughness * roughness);
        let spec_ibl = prefiltered * f_ibl * env_brdf_scale * ibl_str;

        // Subtle cavity/ambient grounding darkening in shadow regions
        let cavity_ao = tex_ao * mix(0.68, 1.0, shadow_vis * 0.55 + 0.45);
        color = (diffuse_ibl + spec_ibl) * cavity_ao + lo;
    }

    // Cinematic Fresnel rim light (separates dark silhouettes & metallic edges)
    if (obj_u.rim.a > 0.001) {
        let fres = pow(1.0 - n_dot_v, 2.8);
        color = color + obj_u.rim.rgb * fres * obj_u.rim.a;
    }

    // HDR Emissive (glowing neon, hot clutch plate, tapered incandescent embers)
    let em_tex_tint = select(vec3<f32>(1.0), pow(max(tex.rgb, vec3<f32>(0.0)), vec3<f32>(2.2)), is_unlit);
    let em = obj_u.emissive.rgb * em_tex_tint * obj_u.emissive.a;
    color = color + em;

    // Optional atmospheric distance fog + subtle volumetric key-light scattering
    if (frame_u.fog.a > 0.0001) {
        let fog_f = 1.0 - exp(-in.view_depth * frame_u.fog.a);
        let fog_lin = pow(max(frame_u.fog.rgb, vec3<f32>(0.0)), vec3<f32>(2.2));
        // Forward-scattering volumetric cone toward key light
        let ray_dir = normalize(in.world_pos - frame_u.camera_pos.xyz);
        let key_dir_v = select(
            normalize(frame_u.light_pos[0].xyz - frame_u.camera_pos.xyz),
            normalize(frame_u.light_pos[0].xyz),
            frame_u.light_pos[0].w > 0.5
        );
        let scatter = pow(max(dot(ray_dir, key_dir_v), 0.0), 4.0) * frame_u.env_params.z;
        let vol_col = fog_lin + frame_u.light_col[0].rgb * scatter * 0.22;
        color = mix(color, vol_col, clamp(fog_f, 0.0, 0.90));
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
