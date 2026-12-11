// Vizvim Quarter-Res Energy-Conserving Film Halation Field
// Ported from Vizvim `halo_prepare` & `halo_blur` (Shaders.metal):
// Highlight-gated scene-referred linear radiance -> separable near (4px) and far (16px)
// Gaussian fields used by postfx.wgsl for red-layer film-base halation transfer BEFORE print curves.

struct HaloUniforms {
    params: vec4<f32>, // x = sigma_texels, y = axis (0=H, 1=V), z = has_3d (0=srgb vello input, 1=linear hdr), w = unused
};

@group(0) @binding(0) var<uniform> hu: HaloUniforms;
@group(0) @binding(1) var src_tex: texture_2d<f32>;
@group(0) @binding(2) var linear_sampler: sampler;

struct VsOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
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
    let lo = c / 12.92;
    let hi = pow(max((c + 0.055) / 1.055, vec3<f32>(0.0)), vec3<f32>(2.4));
    return select(hi, lo, c <= vec3<f32>(0.04045));
}

fn luma709(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
}

// Highlight-gated energy extraction (2x2 box average into quarter-res field)
@fragment
fn fs_halo_prepare(in: VsOut) -> @location(0) vec4<f32> {
    let dims = vec2<f32>(textureDimensions(src_tex));
    let texel = 1.0 / max(dims, vec2<f32>(1.0));
    var acc = vec3<f32>(0.0);
    for (var dy = -1; dy <= 1; dy = dy + 2) {
        for (var dx = -1; dx <= 1; dx = dx + 2) {
            let suv = clamp(in.uv + vec2<f32>(f32(dx), f32(dy)) * texel * 0.75, vec2<f32>(0.001), vec2<f32>(0.999));
            var c = textureSample(src_tex, linear_sampler, suv).rgb;
            if (hu.params.z < 0.5) {
                c = srgb_to_lin(clamp(c, vec3<f32>(0.0), vec3<f32>(1.0)));
            }
            let lum = luma709(c);
            // Only highlights send halation energy (mid-grey has weight 0; matches Vizvim PREMIUM-2)
            let w = smoothstep(0.45, 0.95, lum);
            acc = acc + c * w;
        }
    }
    return vec4<f32>(acc * 0.25, 1.0);
}

// Separable Gaussian blur pass (axis = 0 horizontal, 1 vertical)
@fragment
fn fs_halo_blur(in: VsOut) -> @location(0) vec4<f32> {
    let sig = max(hu.params.x, 0.35);
    let r = min(i32(ceil(3.0 * sig)), 12);
    let dims = vec2<f32>(textureDimensions(src_tex));
    let axis = select(vec2<f32>(0.0, 1.0), vec2<f32>(1.0, 0.0), hu.params.y < 0.5);
    let step_uv = axis / max(dims, vec2<f32>(1.0));
    var sum = vec3<f32>(0.0);
    var norm = 0.0;
    for (var i = -r; i <= r; i = i + 1) {
        let fi = f32(i);
        let w = exp(-0.5 * fi * fi / (sig * sig));
        let suv = clamp(in.uv + step_uv * fi, vec2<f32>(0.001), vec2<f32>(0.999));
        sum = sum + textureSample(src_tex, linear_sampler, suv).rgb * w;
        norm = norm + w;
    }
    return vec4<f32>(sum / max(norm, 1e-5), 1.0);
}
