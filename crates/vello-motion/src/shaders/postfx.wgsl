// Headless Cinema Post-FX, Vizvim Photochemical Film Emulation, AgX / OpenDRT / ACES,
// ASC CDL + Split Toning, Tetrahedral 3D `.cube` LUT, NTSC Broadcast/Tape, Codex Editorial,
// and Crisp Vello 2D Overlay Compositor.

struct PostFxUniforms {
    resolution: vec4<f32>,      // x = width, y = height, z = 1/width, w = 1/height
    dof_params: vec4<f32>,      // x = focus_distance, y = aperture, z = max_blur_px, w = dof_enabled (0/1)
    motion_bloom: vec4<f32>,    // x = motion_blur_shutter, y = bloom_threshold, z = bloom_intensity, w = time_sec
    grade: vec4<f32>,           // x = exposure_mul, y = contrast, z = saturation, w = warmth
    lens: vec4<f32>,            // x = vignette, y = film_grain, z = chromatic_aberration, w = slice_alpha
    clip_x: vec4<f32>,          // x = clip_x_min, y = clip_x_max, z = has_3d (0/1), w = grade_vello_first (0/1)

    // Cinema Grade + Vizvim Film uniforms
    modes: vec4<u32>,           // x = tone_mapper (0=aces,1=agx,2=opendrt,3=linear), y = film_stock (0..11), z = video_fmt (0..5), w = editorial (0..4)
    film_a: vec4<f32>,          // x = stock_amount, y = gauge_short_um, z = halation, w = halation_spread
    film_b: vec4<f32>,          // x = diffusion, y = anamorphic_flare, z = light_leak, w = light_leak_origin
    film_c: vec4<f32>,          // x = grain_mono, y = gate_weave, z = lamp_flicker, w = film_age
    grade_extra: vec4<f32>,     // x = vibrance, y = tint, z = split_balance, w = target_aspect_matte
    cdl_lift: vec4<f32>,        // xyz = lift, w = video_amount
    cdl_gamma: vec4<f32>,       // xyz = gamma, w = editorial_amount
    cdl_gain: vec4<f32>,        // xyz = gain, w = lut_intensity
    shadow_tint: vec4<f32>,     // xyz = shadow_tint, w = lut_size
    highlight_tint: vec4<f32>,  // xyz = highlight_tint, w = frame_index
    anamorphic_tint: vec4<f32>, // xyz = anamorphic_tint, w = ssao_strength
    lut_domain_min: vec4<f32>,  // xyz = domain_min, w = ssao_radius
    lut_domain_max: vec4<f32>,  // xyz = domain_max, w = unused
};

@group(0) @binding(0) var<uniform> u: PostFxUniforms;
@group(0) @binding(1) var hdr_tex: texture_2d<f32>;
@group(0) @binding(2) var aux_tex: texture_2d<f32>;
@group(0) @binding(3) var vello_tex: texture_2d<f32>;
@group(0) @binding(4) var linear_sampler: sampler;
@group(0) @binding(5) var halo_near_tex: texture_2d<f32>;
@group(0) @binding(6) var halo_far_tex: texture_2d<f32>;
@group(0) @binding(7) var lut_tex: texture_3d<f32>;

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

// ---------------------------------------------------------------------------
// Deterministic Hash & Color Space Primitives (Vizvim Jarzynski & Olano pcg4d)
// ---------------------------------------------------------------------------

fn pcg4d(v_in: vec4<u32>) -> vec4<u32> {
    var v = v_in * 1664525u + 1013904223u;
    v.x = v.x + v.y * v.w;
    v.y = v.y + v.z * v.x;
    v.z = v.z + v.x * v.y;
    v.w = v.w + v.y * v.z;
    v = v ^ (v >> vec4<u32>(16u));
    v.x = v.x + v.y * v.w;
    v.y = v.y + v.z * v.x;
    v.z = v.z + v.x * v.y;
    v.w = v.w + v.y * v.z;
    return v;
}

fn h4(c: vec2<i32>, z: u32, w: u32) -> vec4<f32> {
    let p = vec2<u32>(u32(c.x + 4096), u32(c.y + 4096));
    let raw = pcg4d(vec4<u32>(p.x, p.y, z, w));
    return clamp((vec4<f32>(raw) + 0.5) * 2.3283064e-10, vec4<f32>(1e-6), vec4<f32>(1.0 - 1e-6));
}

fn nrm(h: f32) -> f32 {
    return 0.5513289 * log(h / (1.0 - h));
}

fn film_frame(t: f32, fps: f32) -> u32 {
    return u32(max(floor(t * max(fps, 1.0)), 0.0));
}

fn ou_walk(fr: u32, theta: f32, seed: u32) -> f32 {
    let a = 1.0 - clamp(theta, 0.05, 1.0);
    var w = 1.0;
    var s = 0.0;
    var sw = 0.0;
    for (var k = 0u; k < 6u; k = k + 1u) {
        let idx = select(0u, fr - k, fr >= k);
        s = s + w * nrm(h4(vec2<i32>(0, 0), idx, seed).x);
        sw = sw + w * w;
        w = w * a;
        if (w < 0.03) {
            break;
        }
    }
    return s * inverseSqrt(max(sw, 1e-6));
}

fn luma709(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
}

fn to_lin(c: vec3<f32>) -> vec3<f32> {
    let cc = max(c, vec3<f32>(0.0));
    let lo = cc / 12.92;
    let hi = pow((cc + 0.055) / 1.055, vec3<f32>(2.4));
    return select(hi, lo, cc <= vec3<f32>(0.04045));
}

fn to_srgb(l: vec3<f32>) -> vec3<f32> {
    let ll = max(l, vec3<f32>(0.0));
    let lo = ll * 12.92;
    let hi = 1.055 * pow(ll, vec3<f32>(1.0 / 2.4)) - 0.055;
    return select(hi, lo, ll <= vec3<f32>(0.0031308));
}

fn log10_v3(x: vec3<f32>) -> vec3<f32> {
    return log(max(x, vec3<f32>(1e-6))) * 0.4342944819;
}

fn pow10_v3(x: vec3<f32>) -> vec3<f32> {
    return exp(clamp(x, vec3<f32>(-20.0), vec3<f32>(20.0)) * 2.302585093);
}

// ---------------------------------------------------------------------------
// Display Rendering Transforms: ACES, AgX (Troy Sobotka), OpenDRT (Jed Smith)
// ---------------------------------------------------------------------------

fn aces_filmic(x: vec3<f32>) -> vec3<f32> {
    let a = 2.51;
    let b = 0.03;
    let c = 2.43;
    let d = 0.59;
    let e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), vec3<f32>(0.0), vec3<f32>(1.0));
}

fn agx_default_contrast_approx(x: vec3<f32>) -> vec3<f32> {
    let x2 = x * x;
    let x4 = x2 * x2;
    return 15.5 * x4 * x2
         - 40.14 * x4 * x
         + 31.96 * x4
         - 6.868 * x2 * x
         + 0.4298 * x2
         + 0.1191 * x
         - 0.00232;
}

// Analytical AgX (Benjamin Wrensch / Troy Sobotka): inset matrix -> log2 [-12.47393, 4.026069] ->
// 6th-order sigmoidal contrast -> outset matrix -> linear display output.
fn agx_tonemap(val_in: vec3<f32>) -> vec3<f32> {
    let inset = mat3x3<f32>(
        vec3<f32>(0.842479062253094, 0.0423282422610123, 0.0423756549057051),
        vec3<f32>(0.0784335999999992, 0.878468636469772, 0.0784336),
        vec3<f32>(0.0792237451477643, 0.0791661274605434, 0.879142973793104),
    );
    let outset = mat3x3<f32>(
        vec3<f32>(1.19687900512017, -0.0528968517574562, -0.0529716355144438),
        vec3<f32>(-0.0980208811401368, 1.15190312990417, -0.0980434501171241),
        vec3<f32>(-0.0990297440797205, -0.0989611768448433, 1.15107367264116),
    );
    let min_ev = -12.47393;
    let max_ev = 4.026069;
    var val = inset * max(val_in, vec3<f32>(0.0));
    val = clamp(log2(max(val, vec3<f32>(1e-10))), vec3<f32>(min_ev), vec3<f32>(max_ev));
    val = (val - min_ev) / (max_ev - min_ev);
    val = agx_default_contrast_approx(val);
    val = clamp(outset * val, vec3<f32>(0.0), vec3<f32>(1.0));
    // AgX approximation outputs display-encoded ~2.2; convert back to linear so downstream gamma is unified
    return pow(val, vec3<f32>(2.2));
}

// OpenDRT-inspired display rendering transform: achromatic hyperbolic tonescale + highlight desaturation
fn opendrt_tonemap(x_in: vec3<f32>) -> vec3<f32> {
    let x = max(x_in, vec3<f32>(0.0));
    // Achromatic norm weighted toward human brightness perception
    let norm = max(0.0001, length(x * vec3<f32>(0.68, 0.92, 0.52)));
    let p = 1.24;
    let fl = 0.012;
    let ts_num = pow(norm / (norm + 0.58), p);
    let ts = ts_num * (ts_num / (ts_num + fl));
    // Purity / highlight desaturation factor (smoothly approaches white in intense highlights)
    let desat = clamp(pow(norm / (norm + 1.35), 1.65), 0.0, 0.92);
    let ratio = x / max(norm, 1e-5);
    let mapped = ratio * ts;
    let ach = vec3<f32>(ts);
    return clamp(mix(mapped, ach, desat * 0.72), vec3<f32>(0.0), vec3<f32>(1.0));
}

fn apply_tonemap(hdr: vec3<f32>, mode: u32) -> vec3<f32> {
    if (mode == 1u) {
        return agx_tonemap(hdr);
    }
    if (mode == 2u) {
        return opendrt_tonemap(hdr);
    }
    if (mode == 3u) {
        return clamp(hdr, vec3<f32>(0.0), vec3<f32>(1.0));
    }
    return aces_filmic(hdr);
}

// ---------------------------------------------------------------------------
// Vizvim Photochemical Film Emulation (11 Stocks, Kodak Vision3 -> 2383 Print)
// Ported from Vizvim Shaders.metal lines 6138-6858
// ---------------------------------------------------------------------------

fn la_sp(x: vec3<f32>, w: vec3<f32>) -> vec3<f32> {
    return w * log(1.0 + exp(clamp(x / w, vec3<f32>(-40.0), vec3<f32>(40.0))));
}

fn la_band(x: vec3<f32>, dmin: vec3<f32>, g: vec3<f32>) -> vec3<f32> {
    let nxt = vec3<f32>(-3.034, -3.018, -3.010);
    let nwt = vec3<f32>(0.290, 0.272, 0.222);
    let nxs = vec3<f32>(0.727, 0.883, 0.767);
    let nws = vec3<f32>(0.411, 0.472, 0.382);
    return dmin + g * (la_sp(x - nxt, nwt) - la_sp(x - nxs, nws));
}

fn la_logi(x: vec3<f32>) -> vec3<f32> {
    let pd = vec3<f32>(0.052, 0.033, 0.130);
    let px = vec3<f32>(4.116, 4.168, 4.119);
    let p0 = vec3<f32>(1.267, 0.966, 0.644);
    let pw = vec3<f32>(0.216, 0.248, 0.216);
    return pd + (px - pd) / (1.0 + exp(-clamp((x - p0) / pw, vec3<f32>(-40.0), vec3<f32>(40.0))));
}

fn la_logi_inv(d: vec3<f32>) -> vec3<f32> {
    let pd = vec3<f32>(0.052, 0.033, 0.130);
    let px = vec3<f32>(4.116, 4.168, 4.119);
    let p0 = vec3<f32>(1.267, 0.966, 0.644);
    let pw = vec3<f32>(0.216, 0.248, 0.216);
    let t = clamp((d - pd) / (px - pd), vec3<f32>(1e-4), vec3<f32>(1.0 - 1e-4));
    return p0 + pw * log(t / (1.0 - t));
}

fn lane_a_stock_lin(lin_in: vec3<f32>, dev: f32, beta: f32) -> vec3<f32> {
    let nd = vec3<f32>(0.182, 0.578, 0.842);
    let ng = vec3<f32>(0.467, 0.549, 0.528) * clamp(dev, 0.75, 1.35);
    // 18% grey anchored at x = -1.46 -> log10(lin/0.18) - 1.46 = log10(lin) - 0.715
    var x = max(log10_v3(max(lin_in, vec3<f32>(1e-6))) - 0.715, vec3<f32>(-4.0));
    let xm = (x.x + x.y + x.z) / 3.0;
    x = x + beta * (x - vec3<f32>(xm));
    return la_band(x, nd, ng);
}

fn lane_a_print_srgb(dn: vec3<f32>, lad: f32, warmth: f32, dev: f32) -> vec3<f32> {
    let nd = vec3<f32>(0.182, 0.578, 0.842);
    let ng = vec3<f32>(0.467, 0.549, 0.528) * clamp(dev, 0.75, 1.35);
    let pd = vec3<f32>(0.052, 0.033, 0.130);
    let dng = la_band(vec3<f32>(-1.46), nd, ng);
    let tgt = pd + (lad - (pd.x + pd.y + pd.z) / 3.0);
    let p = la_logi_inv(tgt) + dng + 0.30103 * warmth * vec3<f32>(-0.5, 0.0, 0.5);
    let dp = la_logi(p - dn);
    return to_srgb(clamp(pow10_v3(-(dp - pd)), vec3<f32>(0.0), vec3<f32>(1.0)));
}

fn vz_rev_d(x: f32) -> f32 {
    let dmin = 0.12;
    let dmax = 3.6;
    let w = 0.446;
    let x0 = -0.483;
    return dmin + (dmax - dmin) / (1.0 + exp(clamp((x - x0) / w, -40.0, 40.0)));
}

fn vz_rev_out(x: vec3<f32>) -> vec3<f32> {
    let d = vec3<f32>(vz_rev_d(x.r), vz_rev_d(x.g), vz_rev_d(x.b));
    return to_srgb(clamp(pow10_v3(-(d - 0.12)), vec3<f32>(0.0), vec3<f32>(1.0)));
}

fn film_noir(lin_in: vec3<f32>, ortho: bool, gamma_in: f32, lad: f32) -> vec3<f32> {
    let weights = select(vec3<f32>(0.2126, 0.7152, 0.0722), vec3<f32>(0.05, 0.55, 0.40), ortho);
    let e = max(dot(lin_in, weights), 1e-6);
    let g = clamp(gamma_in, 0.5, 1.6);
    let x = log10_v3(vec3<f32>(e)) - 0.715;
    let nd = vec3<f32>(0.182);
    let dn = la_band(x, nd, vec3<f32>(0.52 * g));
    let out = lane_a_print_srgb(dn, lad, 0.0, g);
    return vec3<f32>(luma709(out));
}

fn film_slide(lin_in: vec3<f32>, push: f32, beta: f32) -> vec3<f32> {
    var x = log10_v3(max(lin_in, vec3<f32>(1e-5)) / 0.18);
    x = x * (1.0 + 0.12 * clamp(push, 0.0, 2.0));
    let xm = (x.r + x.g + x.b) / 3.0;
    x = x + clamp(beta, 0.0, 0.6) * (x - vec3<f32>(xm));
    return vz_rev_out(x);
}

fn film_aerochrome(lin_in: vec3<f32>) -> vec3<f32> {
    let ir = 0.8 * lin_in.r + 0.2 * lin_in.g + 3.0 * max(lin_in.g - max(lin_in.r, lin_in.b), 0.0);
    let rec = vec3<f32>(ir, lin_in.r, lin_in.g);
    let x = log10_v3(max(rec, vec3<f32>(1e-5)) / 0.18);
    return vz_rev_out(x);
}

fn film_two_strip(lin_in: vec3<f32>, gamma_in: f32) -> vec3<f32> {
    let k = 0.21;
    let red = lin_in.r;
    let green = (lin_in.g + k * lin_in.b) / (1.0 + k);
    let g = clamp(gamma_in, 0.5, 2.5);
    let d_cyan = clamp(0.8 - g * log(max(red, 1e-4) / 0.18) * 0.43429448, 0.0, 3.0);
    let d_orange = clamp(0.8 - g * log(max(green, 1e-4) / 0.18) * 0.43429448, 0.0, 3.0);
    let d = d_cyan * vec3<f32>(1.0, 0.25, 0.0) + d_orange * vec3<f32>(0.0, 0.75, 1.0);
    return to_srgb(clamp(pow10_v3(-max(d, vec3<f32>(0.0))), vec3<f32>(0.0), vec3<f32>(1.0)));
}

fn apply_vizvim_stock(lin_hdr: vec3<f32>, stock: u32, warmth: f32) -> vec3<f32> {
    if (stock == 1u) {
        // Kodak Vision3 500T -> 2383
        let dn = lane_a_stock_lin(lin_hdr, 1.0, 0.25);
        return lane_a_print_srgb(dn, 1.0, warmth, 1.0);
    }
    if (stock == 2u) {
        // Kodak Vision3 250D daylight -> 2383 (slightly cleaner DIR & brighter lad)
        let dn = lane_a_stock_lin(lin_hdr * vec3<f32>(1.03, 1.01, 0.96), 0.96, 0.20);
        return lane_a_print_srgb(dn, 0.96, warmth, 0.96);
    }
    if (stock == 3u) {
        // Eastman 5254 (1968-77) -> richer amber-red couplers
        let dn = lane_a_stock_lin(lin_hdr * vec3<f32>(1.06, 1.0, 0.91), 1.04, 0.28);
        return lane_a_print_srgb(dn, 1.02, warmth + 0.06, 1.04);
    }
    if (stock == 4u) {
        return film_noir(lin_hdr, false, 1.05, 1.0);
    }
    if (stock == 5u) {
        return film_noir(lin_hdr, true, 1.10, 1.0);
    }
    if (stock == 6u) {
        var out = film_slide(lin_hdr, 0.6, 0.30);
        if (abs(warmth) > 0.001) {
            out = to_srgb(clamp(to_lin(out) * pow10_v3(0.150515 * warmth * vec3<f32>(1.0, 0.0, -1.0)), vec3<f32>(0.0), vec3<f32>(1.0)));
        }
        return out;
    }
    if (stock == 7u) {
        return film_aerochrome(lin_hdr);
    }
    if (stock == 8u) {
        return film_two_strip(lin_hdr, 1.15);
    }
    if (stock == 9u) {
        // Faded archival 2383 print (Vizvim S = (0.30, 0.85, 0.45) + warm base stain)
        let dn = lane_a_stock_lin(lin_hdr, 1.0, 0.25);
        let base_p = lane_a_print_srgb(dn, 1.0, warmth, 1.0);
        let dp = -log10_v3(max(to_lin(base_p), vec3<f32>(1e-4)));
        let fade = 0.62;
        let retain = vec3<f32>(0.30, 0.85, 0.45);
        let faded_d = dp * (1.0 - fade * (1.0 - retain)) + fade * 0.05 * vec3<f32>(0.0, 0.25, 1.0);
        return to_srgb(clamp(pow10_v3(-faded_d), vec3<f32>(0.0), vec3<f32>(1.0)));
    }
    if (stock == 10u) {
        // Bleach bypass / silver retention
        let dn = lane_a_stock_lin(lin_hdr, 1.05, 0.22);
        let base_p = lane_a_print_srgb(dn, 1.0, warmth * 0.5, 1.05);
        var dp = -log10_v3(max(to_lin(base_p), vec3<f32>(1e-4)));
        let mean_d = (dp.r + dp.g + dp.b) / 3.0;
        dp = dp + 0.55 * vec3<f32>(mean_d);
        return to_srgb(clamp(pow10_v3(-dp), vec3<f32>(0.0), vec3<f32>(1.0)));
    }
    if (stock == 11u) {
        // Agfachrome reversal
        var s = film_slide(lin_hdr, 0.4, 0.20);
        let ls = clamp(luma709(s), 0.0, 1.0);
        let sh = (1.0 - ls) * (1.0 - ls);
        let hi = ls * ls;
        s = s + sh * vec3<f32>(-0.02, 0.015, 0.045) + hi * vec3<f32>(0.035, 0.02, -0.03);
        s = mix(vec3<f32>(ls), s, 0.88);
        s.r = mix(s.r, ls, 0.08);
        return clamp(s * 0.96 + 0.02, vec3<f32>(0.0), vec3<f32>(1.0));
    }
    return to_srgb(clamp(lin_hdr, vec3<f32>(0.0), vec3<f32>(1.0)));
}

// ---------------------------------------------------------------------------
// Exact 6-Tetrahedra 3D `.cube` LUT Sampler
// ---------------------------------------------------------------------------

fn sample_lut_tetrahedral(rgb: vec3<f32>) -> vec3<f32> {
    let lut_size_f = max(u.shadow_tint.w, 2.0);
    let max_i = i32(lut_size_f) - 1;
    let n_minus_1 = f32(max_i);
    let dmin = u.lut_domain_min.xyz;
    let dmax = u.lut_domain_max.xyz;
    let norm = clamp((rgb - dmin) / max(dmax - dmin, vec3<f32>(1e-6)), vec3<f32>(0.0), vec3<f32>(1.0)) * n_minus_1;

    let r0 = min(i32(floor(norm.r)), max_i);
    let g0 = min(i32(floor(norm.g)), max_i);
    let b0 = min(i32(floor(norm.b)), max_i);
    let r1 = min(r0 + 1, max_i);
    let g1 = min(g0 + 1, max_i);
    let b1 = min(b0 + 1, max_i);

    let fr = norm.r - f32(r0);
    let fg = norm.g - f32(g0);
    let fb = norm.b - f32(b0);

    let c000 = textureLoad(lut_tex, vec3<i32>(r0, g0, b0), 0).rgb;
    let c111 = textureLoad(lut_tex, vec3<i32>(r1, g1, b1), 0).rgb;

    var c1: vec3<f32>;
    var c2: vec3<f32>;
    var w0: f32;
    var w1: f32;
    var w2: f32;
    var w3: f32;

    if (fr >= fg) {
        if (fg >= fb) {
            c1 = textureLoad(lut_tex, vec3<i32>(r1, g0, b0), 0).rgb;
            c2 = textureLoad(lut_tex, vec3<i32>(r1, g1, b0), 0).rgb;
            w0 = 1.0 - fr; w1 = fr - fg; w2 = fg - fb; w3 = fb;
        } else if (fr >= fb) {
            c1 = textureLoad(lut_tex, vec3<i32>(r1, g0, b0), 0).rgb;
            c2 = textureLoad(lut_tex, vec3<i32>(r1, g0, b1), 0).rgb;
            w0 = 1.0 - fr; w1 = fr - fb; w2 = fb - fg; w3 = fg;
        } else {
            c1 = textureLoad(lut_tex, vec3<i32>(r0, g0, b1), 0).rgb;
            c2 = textureLoad(lut_tex, vec3<i32>(r1, g0, b1), 0).rgb;
            w0 = 1.0 - fb; w1 = fb - fr; w2 = fr - fg; w3 = fg;
        }
    } else if (fb > fg) {
        c1 = textureLoad(lut_tex, vec3<i32>(r0, g0, b1), 0).rgb;
        c2 = textureLoad(lut_tex, vec3<i32>(r0, g1, b1), 0).rgb;
        w0 = 1.0 - fb; w1 = fb - fg; w2 = fg - fr; w3 = fr;
    } else if (fb > fr) {
        c1 = textureLoad(lut_tex, vec3<i32>(r0, g1, b0), 0).rgb;
        c2 = textureLoad(lut_tex, vec3<i32>(r0, g1, b1), 0).rgb;
        w0 = 1.0 - fg; w1 = fg - fb; w2 = fb - fr; w3 = fr;
    } else {
        c1 = textureLoad(lut_tex, vec3<i32>(r0, g1, b0), 0).rgb;
        c2 = textureLoad(lut_tex, vec3<i32>(r1, g1, b0), 0).rgb;
        w0 = 1.0 - fg; w1 = fg - fr; w2 = fr - fb; w3 = fb;
    }

    return c000 * w0 + c1 * w1 + c2 * w2 + c111 * w3;
}

// ---------------------------------------------------------------------------
// Vizvim Dye-Cloud Grain, Light Leak, Scratches/Dust, NTSC Video, Codex Editorial
// ---------------------------------------------------------------------------

fn film_normal(p: vec2<i32>, fr: u32) -> vec4<f32> {
    let h = h4(p, fr, 0x5EEDu);
    return 0.5513289 * log(h / (1.0 - h));
}

fn apply_vizvim_dye_grain(c: vec3<f32>, uv: vec2<f32>, amount: f32, stock: u32, gauge_um: f32, mono_rho: f32, t_sec: f32) -> vec3<f32> {
    let short_side = max(min(u.resolution.x, u.resolution.y), 1.0);
    let um_px = gauge_um / short_side;
    var s48 = vec3<f32>(0.0065, 0.0075, 0.016);
    if (stock == 2u || stock == 6u) {
        s48 = vec3<f32>(0.0055, 0.0065, 0.013);
    } else if (stock == 1u || stock == 9u || stock == 10u) {
        s48 = vec3<f32>(0.0070, 0.0080, 0.020);
    } else if (stock == 3u) {
        s48 = vec3<f32>(0.0080, 0.0090, 0.022);
    } else if (stock == 4u || stock == 5u) {
        s48 = vec3<f32>(0.010, 0.010, 0.010);
    }
    let rho = select(clamp(mono_rho, 0.0, 0.95), 1.0, stock == 4u || stock == 5u);
    let cloud = 2.0;
    let sigma = clamp(amount, 0.0, 3.0) * s48 * sqrt(1809.6 / (um_px * um_px + 12.5663706 * cloud * cloud));
    let fr = film_frame(t_sec, 24.0);
    let p = vec2<i32>(floor(uv * u.resolution.xy));
    let n = film_normal(p, fr);
    let density = sigma * (sqrt(1.0 - rho) * n.rgb + sqrt(rho) * vec3<f32>(n.a));
    // Logistic print derivative: peaks in midtones, clears in toe & shoulder
    return clamp(c - 4.0 * c * (1.0 - c) * density * 2.2, vec3<f32>(0.0), vec3<f32>(1.0));
}

fn apply_film_age(c_in: vec3<f32>, uv: vec2<f32>, age: f32, t_sec: f32) -> vec3<f32> {
    let fr = film_frame(t_sec, 24.0);
    var lin = to_lin(c_in);
    let px = uv * u.resolution.xy;
    // Abrasion micro-lift
    lin = mix(lin, vec3<f32>(0.14, 0.14, 0.13), 0.03 * age);
    // Persistent edge-biased tramline scratches (ported from Vizvim filmScratchField)
    for (var i = 0u; i < 4u; i = i + 1u) {
        let s0 = h4(vec2<i32>(i32(i), 1), 2u, 3u);
        let life = 40u + u32(120.0 * s0.x);
        let ph = u32(f32(life) * s0.y);
        let ep = (fr + ph) / life;
        let k = (fr + ph) - ep * life;
        let h = h4(vec2<i32>(i32(i), i32(ep)), 17u, 3u);
        if (h.x >= age * 0.85) {
            continue;
        }
        let xf = select(0.96 - 0.12 * h.y, 0.04 + 0.12 * h.y, h.w < 0.5);
        let x = u.resolution.x * xf + 2.0 * sin(6.2831853 * (f32(k) / 48.0 + h.z));
        let dx = (px.x - x) / 1.1;
        if (abs(dx) < 3.5) {
            let m = clamp(age * 0.55 * exp(-0.5 * dx * dx), 0.0, 0.75);
            if (h.z < 0.65) {
                lin = mix(lin, vec3<f32>(0.92, 0.90, 0.86), m * 0.65);
            } else {
                lin = lin * (1.0 - m * 0.7);
            }
        }
    }
    // Fine single-frame dust specks
    let cell = vec2<i32>(floor(px / 48.0));
    let dh = h4(cell, fr, 91u);
    if (dh.x < 0.018 * age * age) {
        let center = (vec2<f32>(cell) + dh.yz) * 48.0;
        let d = length(px - center);
        let r = 1.2 + 2.2 * dh.w;
        if (d < r) {
            let m = smoothstep(r, r * 0.3, d) * 0.65;
            lin = select(lin * (1.0 - m), mix(lin, vec3<f32>(0.95), m * 0.5), dh.w > 0.5);
        }
    }
    return to_srgb(clamp(lin, vec3<f32>(0.0), vec3<f32>(1.0)));
}

fn apply_light_leak(c_in: vec3<f32>, uv: vec2<f32>, amt: f32, origin: u32, t_sec: f32) -> vec3<f32> {
    var edge = uv.x;
    if (origin == 1u) {
        edge = 1.0 - uv.x;
    } else if (origin == 2u) {
        edge = uv.y;
    } else if (origin == 3u) {
        edge = 1.0 - uv.y;
    } else if (origin == 4u) {
        edge = length(uv - vec2<f32>(1.0, 0.0));
    }
    var m = exp(-max(edge, 0.0) / 0.28);
    // Coarse organic cloud modulation (Vizvim fx_light_leak)
    let q = uv * u.resolution.xy / max(10.0, min(u.resolution.x, u.resolution.y) / 12.0);
    let qi = vec2<i32>(floor(q));
    let qf = smoothstep(vec2<f32>(0.0), vec2<f32>(1.0), fract(q));
    let n00 = h4(qi, 0u, 0x71u).x;
    let n10 = h4(qi + vec2<i32>(1, 0), 0u, 0x71u).x;
    let n01 = h4(qi + vec2<i32>(0, 1), 0u, 0x71u).x;
    let n11 = h4(qi + vec2<i32>(1, 1), 0u, 0x71u).x;
    let cloud = mix(mix(n00, n10, qf.x), mix(n01, n11, qf.x), qf.y);
    let pulse = 0.82 + 0.26 * sin(t_sec * 1.9 + cloud * 2.2);
    m = m * (0.85 + 0.35 * cloud) * pulse;
    let col = mix(vec3<f32>(1.0, 0.28, 0.06), vec3<f32>(1.0, 0.88, 0.62), clamp(m * amt, 0.0, 1.0));
    let lin = to_lin(c_in) + col * m * amt * 0.72;
    return to_srgb(clamp(lin, vec3<f32>(0.0), vec3<f32>(1.0)));
}

fn sample_source_rgb(uv: vec2<f32>, has_3d: bool) -> vec3<f32> {
    let suv = clamp(uv, vec2<f32>(0.001), vec2<f32>(0.999));
    if (has_3d) {
        return to_srgb(clamp(apply_tonemap(textureSample(hdr_tex, linear_sampler, suv).rgb * max(u.grade.x, 0.05), u.modes.x), vec3<f32>(0.0), vec3<f32>(1.0)));
    }
    return textureSample(vello_tex, linear_sampler, suv).rgb;
}

// 525-line NTSC Broadcast / Tape Emulation (VHS / Hi8 / MiniDV / Betacam / 70s Tube)
fn apply_video_format(c_in: vec3<f32>, uv: vec2<f32>, fmt: u32, amt: f32, t_sec: f32, has_3d: bool) -> vec3<f32> {
    let line_y = floor(uv.y * 480.0);
    let fr = film_frame(t_sec, 29.97);
    let lh = h4(vec2<i32>(i32(line_y), 0), fr, 0xF10u);

    // Chroma bleed/delay horizontal offset (VHS widest, Betacam cleanest)
    var chroma_shift = 0.0045;
    var jitter_amp = 0.0022;
    var scan_depth = 0.08;
    var noise_amp = 0.045;
    if (fmt == 2u) { // Hi8
        chroma_shift = 0.0028; jitter_amp = 0.0012; scan_depth = 0.05; noise_amp = 0.030;
    } else if (fmt == 3u) { // MiniDV
        chroma_shift = 0.0022; jitter_amp = 0.0004; scan_depth = 0.03; noise_amp = 0.022;
    } else if (fmt == 4u) { // Betacam
        chroma_shift = 0.0014; jitter_amp = 0.0003; scan_depth = 0.04; noise_amp = 0.015;
    } else if (fmt == 5u) { // Tube 70s CRT
        chroma_shift = 0.0025; jitter_amp = 0.0006; scan_depth = 0.14; noise_amp = 0.025;
    }

    let tbc = (lh.x - 0.5) * jitter_amp * amt;
    let uvc = vec2<f32>(clamp(uv.x + tbc, 0.001, 0.999), uv.y);
    let left = sample_source_rgb(uvc - vec2<f32>(chroma_shift * amt, 0.0), has_3d);
    let right = sample_source_rgb(uvc + vec2<f32>(chroma_shift * amt, 0.0), has_3d);

    // YIQ-style chroma delay smear while keeping luma crisp
    let y = luma709(c_in);
    let c_smear = 0.5 * (left + right);
    let y_smear = luma709(c_smear);
    var out = vec3<f32>(y) + (c_smear - vec3<f32>(y_smear)) * 1.15;

    // Subtle 480i scanline modulation
    let scan = 1.0 - scan_depth * amt * (0.5 + 0.5 * sin(uv.y * 480.0 * 3.14159265));
    out = out * scan;

    // VHS bottom head-switching tear & occasional dropout speck
    if (fmt == 1u && uv.y > 0.965) {
        out = mix(out, vec3<f32>(lh.y * 0.75 + 0.2), 0.35 * amt);
    }
    if (fmt == 1u && lh.z > 0.994) {
        out = mix(out, vec3<f32>(0.92), 0.55 * amt);
    }
    // CRT warm phosphor hum bar
    if (fmt == 5u) {
        let hum = 1.0 + 0.04 * amt * sin((uv.y * 2.0 + t_sec * 0.6) * 6.2831853);
        out = out * hum * vec3<f32>(1.03, 1.00, 0.96);
    }
    // Fine analog tape snow
    let pn = h4(vec2<i32>(floor(uv * u.resolution.xy)), fr, 0xA4u).x - 0.5;
    out = clamp(out + vec3<f32>(pn * noise_amp * amt), vec3<f32>(0.0), vec3<f32>(1.0));
    return mix(c_in, out, amt);
}

// Vizvim Codex Editorial Styles (Chiaroscuro / Sfumato / CodexInk / BanknoteEngraving)
fn apply_editorial_style(c_in: vec3<f32>, uv: vec2<f32>, style: u32, amt: f32, t_sec: f32, has_3d: bool) -> vec3<f32> {
    let texel = u.resolution.zw;
    let aspect = u.resolution.x / max(u.resolution.y, 1.0);
    let l0 = luma709(c_in);

    // Local blurred luminance for form/edge queries
    let off = texel * 5.0;
    let lx1 = luma709(sample_source_rgb(uv + vec2<f32>(off.x, 0.0), has_3d));
    let lx0 = luma709(sample_source_rgb(uv - vec2<f32>(off.x, 0.0), has_3d));
    let ly1 = luma709(sample_source_rgb(uv + vec2<f32>(0.0, off.y), has_3d));
    let ly0 = luma709(sample_source_rgb(uv - vec2<f32>(0.0, off.y), has_3d));
    let blur_l = 0.25 * (lx1 + lx0 + ly1 + ly0);

    if (style == 1u) {
        // Chiaroscuro: raking upper-left key light + Caravaggio umber shadows
        let g = vec2<f32>(lx1 - lx0, ly1 - ly0) * 6.5;
        let n = normalize(vec3<f32>(-g * 1.4, 1.0));
        let ldir = normalize(vec3<f32>(-0.62, -0.58, 0.52));
        let rel = clamp(dot(n, ldir) / ldir.z, 0.0, 2.0);
        let pool = 1.0 - smoothstep(0.22, 1.05, length((uv - vec2<f32>(0.42, 0.36)) * vec2<f32>(aspect, 1.0)));
        let field = 1.15 * pow(max(rel, 0.01), 1.35) * (0.45 + 0.65 * pool);
        var c = c_in * (0.06 + 1.08 * field);
        let umbra = vec3<f32>(0.028, 0.020, 0.016);
        c = mix(c, umbra, 0.62 * (1.0 - smoothstep(0.10, 0.68, field)));
        c = c * mix(vec3<f32>(1.0), vec3<f32>(1.09, 0.97, 0.82), smoothstep(0.25, 0.90, field));
        return mix(c_in, clamp(c, vec3<f32>(0.0), vec3<f32>(1.0)), amt);
    }
    if (style == 2u) {
        // Sfumato: edge-dissolving atmospheric smoke + warm varnish glaze
        let edge = smoothstep(0.015, 0.16, abs(l0 - blur_l));
        var c = mix(c_in, vec3<f32>(blur_l) * 0.5 + c_in * 0.5, 0.65 * edge);
        let veil = vec3<f32>(0.48, 0.42, 0.33);
        c = mix(c, veil, 0.32 * (1.0 - smoothstep(0.0, 0.55, luma709(c))));
        c = mix(vec3<f32>(luma709(c)), c, 0.72) * vec3<f32>(1.05, 0.98, 0.87);
        return mix(c_in, clamp(c, vec3<f32>(0.0), vec3<f32>(1.0)), amt);
    }
    if (style == 3u) {
        // Codex Ink: 8 fps boiled hatching + contour ink on warm vellum
        let boil_fr = film_frame(t_sec, 8.0);
        let jitter = (h4(vec2<i32>(floor(uv * 220.0)), boil_fr, 0xC0DEu).xy - 0.5) * 1.4;
        let px = uv * u.resolution.xy + jitter;
        let diag1 = sin((px.x + px.y) * 1.15);
        let diag2 = sin((px.x - px.y) * 1.15);
        let hatch1 = smoothstep(0.0, 0.35, diag1 + (1.0 - l0) * 1.4 - 0.65);
        let hatch2 = smoothstep(0.0, 0.35, diag2 + (0.45 - l0) * 2.1 - 0.55);
        let contour = smoothstep(0.04, 0.18, length(vec2<f32>(lx1 - lx0, ly1 - ly0)));
        let ink_mask = clamp(max(max(hatch1 * 0.65, hatch2 * 0.8), contour * 0.95), 0.0, 1.0);
        let paper = vec3<f32>(0.93, 0.89, 0.81);
        let ink = vec3<f32>(0.14, 0.11, 0.09);
        let out = mix(paper, ink, ink_mask);
        return mix(c_in, out, amt);
    }
    if (style == 4u) {
        // Banknote Engraving: line screen + indigo/vellum print + selective vermillion accent!
        let px = uv * u.resolution.xy;
        let angle_p = px.x * 0.5 + px.y * 0.866;
        let wave = sin(angle_p * 1.35 + sin(px.x * 0.04) * 1.8);
        let line_w = (1.0 - l0) * 1.45;
        let engrave = smoothstep(-0.15, 0.25, wave + line_w - 0.72);
        let cross = smoothstep(-0.15, 0.25, sin((px.x * 0.866 - px.y * 0.5) * 1.25) + (0.42 - l0) * 1.8 - 0.5);
        let ink_m = clamp(max(engrave * 0.85, cross * 0.72), 0.0, 1.0);
        let paper = vec3<f32>(0.94, 0.92, 0.87);
        let indigo = vec3<f32>(0.09, 0.15, 0.28);
        var out = mix(paper, indigo, ink_m);
        // Selective vermillion accent preservation (Vizvim security-print id 207)
        let red_excess = clamp((c_in.r - max(c_in.g, c_in.b)) * 3.2, 0.0, 1.0) * smoothstep(0.12, 0.45, l0);
        out = mix(out, clamp(c_in * vec3<f32>(1.18, 0.86, 0.78), vec3<f32>(0.0), vec3<f32>(1.0)), red_excess * 0.85);
        return mix(c_in, out, amt);
    }
    return c_in;
}

// ---------------------------------------------------------------------------
// 3D Motion Blur + Optical Main Fragment
// ---------------------------------------------------------------------------

fn sample_hdr_motion(uv: vec2<f32>, vel: vec2<f32>, shutter: f32) -> vec3<f32> {
    let speed = length(vel);
    if (shutter <= 0.001 || speed <= 0.0006) {
        return textureSample(hdr_tex, linear_sampler, uv).rgb;
    }
    let clamped_vel = vel * min(shutter, 1.0) * min(0.055 / speed, 1.0);
    var acc = vec3<f32>(0.0);
    let taps = 7;
    for (var i = 0; i < taps; i = i + 1) {
        let t = (f32(i) / f32(taps - 1)) - 0.5;
        let suv = clamp(uv + clamped_vel * t, vec2<f32>(0.001), vec2<f32>(0.999));
        acc = acc + textureSample(hdr_tex, linear_sampler, suv).rgb;
    }
    return acc / f32(taps);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    var uv = in.uv;
    let texel = u.resolution.zw;
    let t_sec = u.motion_bloom.w;
    let has_3d = u.clip_x.z > 0.5;
    let grade_vello_first = u.clip_x.w > 0.5;

    // Optional horizontal wipe clip
    if (uv.x < u.clip_x.x || uv.x > u.clip_x.y) {
        return vec4<f32>(0.0, 0.0, 0.0, 0.0);
    }

    // Optional theatrical cinema aspect matte (2.39:1, 1.85:1, 1.37:1, 1:1)
    let target_aspect = u.grade_extra.w;
    if (target_aspect > 0.01) {
        let cur_aspect = u.resolution.x / max(u.resolution.y, 1.0);
        if (target_aspect > cur_aspect + 0.01) {
            let active_h = cur_aspect / target_aspect;
            let bar = 0.5 * (1.0 - active_h);
            if (uv.y < bar || uv.y > 1.0 - bar) {
                return vec4<f32>(0.0, 0.0, 0.0, clamp(u.lens.w, 0.0, 1.0));
            }
        } else if (target_aspect < cur_aspect - 0.01) {
            let active_w = target_aspect / cur_aspect;
            let bar = 0.5 * (1.0 - active_w);
            if (uv.x < bar || uv.x > 1.0 - bar) {
                return vec4<f32>(0.0, 0.0, 0.0, clamp(u.lens.w, 0.0, 1.0));
            }
        }
    }

    // 0. Physical Gate Weave (Ornstein-Uhlenbeck walk on 24fps film clock; grain stays in screen space!)
    let weave_amt = u.film_c.y;
    let short_side = max(min(u.resolution.x, u.resolution.y), 1.0);
    let um_px = max(u.film_a.y, 1000.0) / short_side;
    if (weave_amt > 0.001) {
        let fr = film_frame(t_sec, 24.0);
        let weave_um = 24.0 * weave_amt;
        let w_off = vec2<f32>(0.5 * ou_walk(fr, 1.0, 1u), ou_walk(fr, 0.25, 2u)) * (weave_um / um_px) * texel;
        uv = clamp(uv + w_off, vec2<f32>(0.001), vec2<f32>(0.999));
    }

    // 1. Acquire scene-referred linear HDR base (either 3D PBR buffer OR sRGB-decoded Vello 2D scene)
    var hdr: vec3<f32>;
    let vello_raw = textureSample(vello_tex, linear_sampler, uv);
    let v_alpha = clamp(vello_raw.a, 0.0, 1.0);

    if (has_3d) {
        let center_aux = textureSample(aux_tex, linear_sampler, uv);
        let center_depth = center_aux.r;
        let center_vel = center_aux.gb;

        let shutter = u.motion_bloom.x;
        hdr = sample_hdr_motion(uv, center_vel, shutter);

        // Depth-Based Screen-Space Contact Ambient Occlusion (SSAO)
        let ssao_str = clamp(u.anamorphic_tint.w, 0.0, 1.5);
        let ssao_rad_world = max(u.lut_domain_min.w, 0.06);
        if (ssao_str > 0.005 && center_depth > 0.05 && center_depth < 60.0) {
            let px_coord = vec2<i32>(i32(in.uv.x * u.resolution.x), i32(in.uv.y * u.resolution.y));
            let rand_ang = h4(px_coord, 17u, 91u).x * 6.2831853;
            let rad_px = clamp(ssao_rad_world * 72.0 / max(center_depth, 0.6), 4.0, 28.0);
            var occ = 0.0;
            var valid_taps = 0.0;
            for (var k = 0; k < 8; k = k + 1) {
                let fk = f32(k);
                let ang = rand_ang + fk * 2.39996323;
                let ring = sqrt((fk + 0.5) / 8.0);
                let off = vec2<f32>(cos(ang), sin(ang)) * (rad_px * ring) * texel;
                let suv = clamp(uv + off, vec2<f32>(0.001), vec2<f32>(0.999));
                let s_depth = textureSample(aux_tex, linear_sampler, suv).r;
                if (s_depth > 0.05 && s_depth < 65.0) {
                    let diff = center_depth - s_depth;
                    // Count only local contact occlusion within physical neighborhood (no haloing across distant silhouettes)
                    let near_w = smoothstep(0.012, ssao_rad_world * 0.42, diff);
                    let far_w = 1.0 - smoothstep(ssao_rad_world * 0.65, ssao_rad_world * 2.1, diff);
                    occ = occ + near_w * far_w;
                    valid_taps = valid_taps + 1.0;
                }
            }
            let ao_ratio = occ / max(valid_taps, 1.0);
            let ao = 1.0 - clamp(ao_ratio * ssao_str * 1.55, 0.0, 0.68);
            hdr = hdr * ao;
        }

        // Depth-of-Field Vogel-Disk Bokeh (Rack Focus)
        let dof_enabled = u.dof_params.w > 0.5;
        let focus_dist = max(u.dof_params.x, 0.15);
        let aperture = u.dof_params.y;
        let max_blur = u.dof_params.z;

        if (dof_enabled && aperture > 0.005 && center_depth > 0.001) {
            let coc_norm = clamp(abs(center_depth - focus_dist) / (focus_dist * 0.65) * aperture, 0.0, 1.0);
            let radius_px = coc_norm * max_blur;
            if (radius_px > 0.6) {
                var bokeh_sum = hdr;
                var weight_sum = 1.0;
                let golden_angle = 2.39996323;
                let samples = 16;
                for (var i = 0; i < samples; i = i + 1) {
                    let fi = f32(i) + 0.5;
                    let r = sqrt(fi / f32(samples)) * radius_px;
                    let theta = fi * golden_angle;
                    let offset = vec2<f32>(cos(theta), sin(theta)) * r * texel;
                    let suv = clamp(uv + offset, vec2<f32>(0.001), vec2<f32>(0.999));
                    let s_aux = textureSample(aux_tex, linear_sampler, suv);
                    let s_depth = s_aux.r;
                    let s_coc = clamp(abs(s_depth - focus_dist) / (focus_dist * 0.65) * aperture, 0.0, 1.0);
                    var w = 1.0;
                    if (s_depth < center_depth - 0.15 && s_coc < coc_norm * 0.5) {
                        w = 0.0;
                    }
                    let s_col = textureSample(hdr_tex, linear_sampler, suv).rgb;
                    let luma_boost = 1.0 + max(luma709(s_col) - 0.85, 0.0) * 0.35;
                    bokeh_sum = bokeh_sum + s_col * (w * luma_boost);
                    weight_sum = weight_sum + (w * luma_boost);
                }
                hdr = bokeh_sum / max(weight_sum, 0.001);
            }
        }
        if (grade_vello_first && v_alpha > 0.001) {
            hdr = mix(hdr, to_lin(vello_raw.rgb), v_alpha);
        }
    } else {
        // Pure 2D scene: Vello rendered directly onto `vello_tex` (opaque base_color)
        hdr = to_lin(vello_raw.rgb);
    }

    // Radial Lens Chromatic Aberration
    let ca = u.lens.z;
    if (ca > 0.001) {
        let from_center = uv - vec2<f32>(0.5, 0.5);
        let shift = from_center * ca * 0.006;
        let suv_r = clamp(uv + shift, vec2<f32>(0.001), vec2<f32>(0.999));
        let suv_b = clamp(uv - shift, vec2<f32>(0.001), vec2<f32>(0.999));
        let r_ch = select(to_lin(textureSample(vello_tex, linear_sampler, suv_r).rgb).r, textureSample(hdr_tex, linear_sampler, suv_r).r, has_3d);
        let b_ch = select(to_lin(textureSample(vello_tex, linear_sampler, suv_b).rgb).b, textureSample(hdr_tex, linear_sampler, suv_b).b, has_3d);
        hdr = vec3<f32>(mix(hdr.r, r_ch, 0.38), hdr.g, mix(hdr.b, b_ch, 0.38));
    }

    // 2. Dual-Ring HDR Bloom (when bloom_intensity > 0)
    let bloom_thresh = u.motion_bloom.y;
    let bloom_int = u.motion_bloom.z;
    if (bloom_int > 0.001 && has_3d) {
        var bloom_acc = vec3<f32>(0.0);
        for (var r_idx = 0; r_idx < 2; r_idx = r_idx + 1) {
            let rad = select(6.0, 18.0, r_idx == 1);
            let ring_w = select(0.65, 0.35, r_idx == 1);
            for (var k = 0; k < 8; k = k + 1) {
                let ang = (f32(k) / 8.0) * 6.2831853 + f32(r_idx) * 0.39;
                let suv = clamp(uv + vec2<f32>(cos(ang), sin(ang)) * rad * texel, vec2<f32>(0.001), vec2<f32>(0.999));
                let sc = textureSample(hdr_tex, linear_sampler, suv).rgb;
                let lum = luma709(sc);
                let bright = max(sc * smoothstep(bloom_thresh * 0.75, bloom_thresh * 1.4, lum), vec3<f32>(0.0));
                bloom_acc = bloom_acc + bright * ring_w;
            }
        }
        bloom_acc = bloom_acc / 8.0;
        hdr = hdr + bloom_acc * vec3<f32>(1.08, 0.96, 0.88) * bloom_int;
    }

    // 3. Vizvim Energy-Conserving Quarter-Res Red-Layer Halation Transfer (BEFORE Print Curve!)
    let halo_amt = u.film_a.z;
    let diff_amt = u.film_b.x;
    if (halo_amt > 0.001 || diff_amt > 0.001) {
        let h_near = textureSample(halo_near_tex, linear_sampler, uv).rgb;
        let h_far = textureSample(halo_far_tex, linear_sampler, uv).rgb;
        let xc = hdr * smoothstep(0.45, 0.95, luma709(hdr));

        if (halo_amt > 0.001) {
            let sig_px = max(65.0 * u.film_a.w, 1.0) / max(um_px, 0.5);
            let s2 = (1.19 * sig_px) * (1.19 * sig_px);
            var h_field: vec3<f32>;
            if (s2 <= 16.0) {
                h_field = mix(xc, h_near, clamp(s2 / 16.0, 0.0, 1.0));
            } else {
                h_field = mix(h_near, h_far, clamp((s2 - 16.0) / 240.0, 0.0, 1.0));
            }
            var h_diff = max(h_field - xc, vec3<f32>(0.0));
            let is_mono = (u.modes.y == 4u || u.modes.y == 5u);
            if (is_mono) {
                h_diff = vec3<f32>(luma709(h_diff));
            }
            let g_r = 0.24 * halo_amt;
            let scatter = select(vec3<f32>(g_r, g_r * 0.28, 0.0), vec3<f32>(g_r), is_mono);
            hdr = hdr + scatter * h_diff;
        }

        // Black Pro-Mist / Glimmerglass Highlight Diffusion
        if (diff_amt > 0.001) {
            let mist = mix(h_near, h_far, 0.45);
            hdr = hdr + mist * diff_amt * 0.32;
        }
    }

    // 4. Vizvim Gated Anamorphic Horizontal Lens Streak & Mirrored Ghosts
    let flare_amt = u.film_b.y;
    if (flare_amt > 0.001) {
        var streak = vec3<f32>(0.0);
        var wsum = 0.0;
        let len = 0.22;
        for (var i = -6; i <= 6; i = i + 1) {
            let d = f32(i) / 6.0;
            let w = exp(-abs(d) * 3.0);
            let suv = clamp(uv + vec2<f32>(d * len, 0.0), vec2<f32>(0.001), vec2<f32>(0.999));
            let sc = textureSample(halo_near_tex, linear_sampler, suv).rgb;
            streak = streak + sc * w;
            wsum = wsum + w;
        }
        streak = (streak / max(wsum, 1e-4)) * u.anamorphic_tint.xyz;
        var ghosts = vec3<f32>(0.0);
        for (var g_i = 1; g_i <= 3; g_i = g_i + 1) {
            let guv = clamp(vec2<f32>(0.5) - 0.55 * f32(g_i) * (uv - vec2<f32>(0.5)), vec2<f32>(0.001), vec2<f32>(0.999));
            ghosts = ghosts + textureSample(halo_far_tex, linear_sampler, guv).rgb;
        }
        ghosts = ghosts / 3.0;
        hdr = hdr + streak * flare_amt * 0.55 + ghosts * u.anamorphic_tint.xyz * flare_amt * 0.16;
    }

    // 5. Exposure + Lamp Micro-Flicker + Photochemical Film Stock OR Display Tone Mapper
    var exp_mul = max(u.grade.x, 0.02);
    let flicker = u.film_c.z;
    if (flicker > 0.001) {
        let fr = film_frame(t_sec, 24.0);
        exp_mul = exp_mul * exp2(0.06 * flicker * ou_walk(fr, 0.5, 3u));
    }
    let exposed = hdr * exp_mul;

    let base_ldr = to_srgb(apply_tonemap(exposed, u.modes.x));
    var ldr = base_ldr;

    let stock = u.modes.y;
    let stock_amt = u.film_a.x;
    if (stock != 0u && stock_amt > 0.001) {
        let film_out = apply_vizvim_stock(exposed, stock, u.grade.w);
        ldr = mix(base_ldr, film_out, stock_amt);
    }

    // 6. Primary Color Grading: ASC CDL (Lift/Gamma/Gain) + Warmth/Tint + Split Tone + Vibrance + Contrast
    let lift = u.cdl_lift.xyz;
    let gamma_v = max(u.cdl_gamma.xyz, vec3<f32>(0.1));
    let gain_v = max(u.cdl_gain.xyz, vec3<f32>(0.05));
    ldr = pow(clamp(ldr * gain_v + lift, vec3<f32>(0.0), vec3<f32>(1.0)), vec3<f32>(1.0) / gamma_v);

    // Apply warmth/tint directly when not already handled by negative printer lights (stocks 1..=3)
    let warmth = u.grade.w;
    let tint = u.grade_extra.y;
    if (stock == 0u || stock > 3u || stock_amt < 0.99) {
        let w_scale = select(1.0, 1.0 - stock_amt, stock >= 1u && stock <= 3u);
        ldr = ldr * vec3<f32>(
            1.0 + warmth * 0.14 * w_scale + tint * 0.06,
            1.0 + warmth * 0.03 * w_scale - tint * 0.09,
            1.0 - warmth * 0.16 * w_scale + tint * 0.06,
        );
    } else if (abs(tint) > 0.001) {
        ldr = ldr * vec3<f32>(1.0 + tint * 0.06, 1.0 - tint * 0.09, 1.0 + tint * 0.06);
    }

    // Split Toning (cool shadows / warm highlights around pivot)
    let st_sh = u.shadow_tint.xyz;
    let st_hi = u.highlight_tint.xyz;
    if (dot(st_sh, st_sh) > 1e-7 || dot(st_hi, st_hi) > 1e-7) {
        let lum = clamp(luma709(ldr), 0.0, 1.0);
        let pivot = u.grade_extra.z;
        let sh_w = clamp((pivot - lum) / max(pivot, 0.05), 0.0, 1.0);
        let hi_w = clamp((lum - pivot) / max(1.0 - pivot, 0.05), 0.0, 1.0);
        ldr = ldr + st_sh * (sh_w * sh_w) + st_hi * (hi_w * hi_w);
    }

    // Skin-Safe Vibrance + Saturation + Contrast
    let vib = u.grade_extra.x;
    if (abs(vib) > 0.001) {
        let mx = max(ldr.r, max(ldr.g, ldr.b));
        let mn = min(ldr.r, min(ldr.g, ldr.b));
        let sat_est = mx - mn;
        let l_v = luma709(ldr);
        let boost = 1.0 + vib * (1.0 - sat_est);
        ldr = mix(vec3<f32>(l_v), ldr, max(boost, 0.0));
    }
    let gray = luma709(ldr);
    ldr = mix(vec3<f32>(gray), ldr, max(u.grade.z, 0.0));
    ldr = (ldr - vec3<f32>(0.5)) * max(u.grade.y, 0.1) + vec3<f32>(0.5);
    ldr = clamp(ldr, vec3<f32>(0.0), vec3<f32>(1.0));

    // 7. Tetrahedral 3D `.cube` LUT
    let lut_int = u.cdl_gain.w;
    if (lut_int > 0.001) {
        let lut_col = sample_lut_tetrahedral(ldr);
        ldr = clamp(mix(ldr, lut_col, lut_int), vec3<f32>(0.0), vec3<f32>(1.0));
    }

    // 8. Vizvim Editorial Codex Styles & 525-line NTSC Broadcast/Tape
    if (u.modes.w != 0u && u.cdl_gamma.w > 0.001) {
        ldr = apply_editorial_style(ldr, uv, u.modes.w, u.cdl_gamma.w, t_sec, has_3d);
    }
    if (u.modes.z != 0u && u.cdl_lift.w > 0.001) {
        ldr = apply_video_format(ldr, uv, u.modes.z, u.cdl_lift.w, t_sec, has_3d);
    }

    // 9. Organic Edge Light Leak & Archival Film Damage (Dust + Tramline Scratches)
    if (u.film_b.z > 0.001) {
        ldr = apply_light_leak(ldr, uv, u.film_b.z, u.modes.y * 0u + u32(u.film_b.w + 0.5), t_sec);
    }
    if (u.film_c.w > 0.001) {
        ldr = apply_film_age(ldr, uv, u.film_c.w, t_sec);
    }

    // 10. Natural Optical Vignette
    let vig = u.lens.x;
    if (vig > 0.001) {
        let d = distance(uv, vec2<f32>(0.5, 0.5)) * 1.42;
        let vig_factor = 1.0 - smoothstep(0.45, 1.18, d) * clamp(vig, 0.0, 1.0);
        ldr = ldr * vig_factor;
    }

    // 11. Composite Crisp Vello 2D Overlay on Top (when 3D scene & grade_vello_first is false)
    if (has_3d && !grade_vello_first && v_alpha > 0.001) {
        ldr = mix(ldr, vello_raw.rgb, v_alpha);
    }

    // 12. Vizvim 24fps Kodak RMS Dye-Cloud Film Grain (in screen space, independent of gate weave)
    let grain_amp = u.lens.y;
    if (grain_amp > 0.0005) {
        ldr = apply_vizvim_dye_grain(ldr, in.uv, grain_amp, stock, max(u.film_a.y, 4010.0), u.film_c.x, t_sec);
    }

    return vec4<f32>(clamp(ldr, vec3<f32>(0.0), vec3<f32>(1.0)), clamp(u.lens.w, 0.0, 1.0));
}
