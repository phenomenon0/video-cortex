// GPU Dual-Frame Cinema & Documentary Video Transition Engine
// Evaluates 20 curated transitions across outgoing Scene A (`tex_a`) and incoming Scene B (`tex_b`)
// in a single fullscreen Vulkan fragment pass at 100+ fps.

struct TransitionUniforms {
    params: vec4<f32>,  // x = progress (0..1), y = width, z = height, w = time_sec
    extra: vec4<u32>,   // x = kind_id, y = seed, z = unused, w = unused
};

@group(0) @binding(0) var<uniform> tu: TransitionUniforms;
@group(0) @binding(1) var tex_a: texture_2d<f32>;
@group(0) @binding(2) var tex_b: texture_2d<f32>;
@group(0) @binding(3) var linear_sampler: sampler;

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

fn luma709(c: vec3<f32>) -> f32 {
    return dot(c, vec3<f32>(0.2126, 0.7152, 0.0722));
}

fn ease_in_out_cubic(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0);
    return select(1.0 - pow(-2.0 * x + 2.0, 3.0) * 0.5, 4.0 * x * x * x, x < 0.5);
}

fn ease_in_out_expo(t: f32) -> f32 {
    let x = clamp(t, 0.0, 1.0);
    if (x <= 0.0) { return 0.0; }
    if (x >= 1.0) { return 1.0; }
    return select(1.0 - 0.5 * pow(2.0, -14.0 * (x - 0.5)), 0.5 * pow(2.0, 14.0 * (x - 0.5)), x < 0.5);
}

fn hash21(p: vec2<f32>) -> f32 {
    var p3 = fract(vec3<f32>(p.x, p.y, p.x) * 0.1031);
    p3 = p3 + dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

fn vnoise(p: vec2<f32>) -> f32 {
    let i = floor(p);
    let f = smoothstep(vec2<f32>(0.0), vec2<f32>(1.0), fract(p));
    return mix(
        mix(hash21(i), hash21(i + vec2<f32>(1.0, 0.0)), f.x),
        mix(hash21(i + vec2<f32>(0.0, 1.0)), hash21(i + vec2<f32>(1.0, 1.0)), f.x),
        f.y,
    );
}

fn fbm(p_in: vec2<f32>) -> f32 {
    var p = p_in;
    var acc = 0.0;
    var amp = 0.5;
    for (var i = 0; i < 4; i = i + 1) {
        acc = acc + amp * vnoise(p);
        p = p * 2.04 + vec2<f32>(17.3, 9.2);
        amp = amp * 0.5;
    }
    return acc;
}

fn sample_a(uv: vec2<f32>) -> vec3<f32> {
    return textureSample(tex_a, linear_sampler, clamp(uv, vec2<f32>(0.001), vec2<f32>(0.999))).rgb;
}

fn sample_b(uv: vec2<f32>) -> vec3<f32> {
    return textureSample(tex_b, linear_sampler, clamp(uv, vec2<f32>(0.001), vec2<f32>(0.999))).rgb;
}

// Directional Whip Pan / Motion-Blurred Slide helper
fn whip_pan(uv: vec2<f32>, p: f32, dir: vec2<f32>, blur_scale: f32) -> vec3<f32> {
    let e = ease_in_out_expo(p);
    // Velocity bell curve peaks sharply at p = 0.5
    let vel = sin(clamp(p, 0.0, 1.0) * 3.14159265);
    let blur = dir * vel * vel * blur_scale;
    var acc = vec3<f32>(0.0);
    let taps = 13;
    for (var i = 0; i < taps; i = i + 1) {
        let s = (f32(i) / f32(taps - 1)) - 0.5;
        let sample_uv = uv + blur * s;
        // Shift outgoing along `dir * e` and bring incoming in from `-dir * (1 - e)`
        let shifted = sample_uv + dir * e;
        let in_a = shifted.x >= 0.0 && shifted.x <= 1.0 && shifted.y >= 0.0 && shifted.y <= 1.0;
        let uv_b = shifted - dir;
        if (in_a) {
            acc = acc + sample_a(shifted);
        } else {
            acc = acc + sample_b(uv_b);
        }
    }
    return acc / f32(taps);
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4<f32> {
    let uv = in.uv;
    let p = clamp(tu.params.x, 0.0, 1.0);
    let kind = tu.extra.x;
    let aspect = tu.params.y / max(tu.params.z, 1.0);
    let t_sec = tu.params.w;

    // 0 = Cut
    if (kind == 0u) {
        return vec4<f32>(select(sample_a(uv), sample_b(uv), p >= 0.5), 1.0);
    }

    // 1 = Crossfade (smooth perceptual dissolve)
    if (kind == 1u) {
        let e = ease_in_out_cubic(p);
        return vec4<f32>(mix(sample_a(uv), sample_b(uv), e), 1.0);
    }

    // 2 = FadeToBlack (smooth dip to black)
    if (kind == 2u) {
        if (p < 0.5) {
            let k = 1.0 - ease_in_out_cubic(p * 2.0);
            return vec4<f32>(sample_a(uv) * k, 1.0);
        }
        let k = ease_in_out_cubic((p - 0.5) * 2.0);
        return vec4<f32>(sample_b(uv) * k, 1.0);
    }

    // 3 = WipeLeft (feathered cinema wipe)
    if (kind == 3u) {
        let e = ease_in_out_cubic(p);
        let m = smoothstep(e - 0.025, e + 0.025, uv.x);
        return vec4<f32>(mix(sample_b(uv), sample_a(uv), m), 1.0);
    }

    // 4..7 = WhipPanLeft / Right / Up / Down
    if (kind == 4u) { return vec4<f32>(whip_pan(uv, p, vec2<f32>(1.0, 0.0), 0.14), 1.0); }
    if (kind == 5u) { return vec4<f32>(whip_pan(uv, p, vec2<f32>(-1.0, 0.0), 0.14), 1.0); }
    if (kind == 6u) { return vec4<f32>(whip_pan(uv, p, vec2<f32>(0.0, 1.0), 0.14), 1.0); }
    if (kind == 7u) { return vec4<f32>(whip_pan(uv, p, vec2<f32>(0.0, -1.0), 0.14), 1.0); }

    // 8 = LumaFade (darks bleed first — invisible documentary dissolve)
    if (kind == 8u) {
        let ca = sample_a(uv);
        let cb = sample_b(uv);
        let la = luma709(ca);
        let thresh = mix(-0.18, 1.18, ease_in_out_cubic(p));
        let m = smoothstep(thresh - 0.18, thresh + 0.18, 1.0 - la);
        return vec4<f32>(mix(ca, cb, m), 1.0);
    }

    // 9 = LumaFadeBright (highlights bloom into incoming shot)
    if (kind == 9u) {
        let ca = sample_a(uv);
        let cb = sample_b(uv);
        let la = luma709(ca);
        let thresh = mix(-0.18, 1.18, ease_in_out_cubic(p));
        let m = smoothstep(thresh - 0.18, thresh + 0.18, la);
        return vec4<f32>(mix(ca, cb, m), 1.0);
    }

    // 10 = OpticalCrossZoom (radial zoom blur punch + subtle edge chromatic split)
    if (kind == 10u) {
        let strength = sin(p * 3.14159265) * 0.42;
        let center = vec2<f32>(0.5, 0.5);
        let to_center = center - uv;
        let dissolve = ease_in_out_expo(p);
        var acc = vec3<f32>(0.0);
        var total = 0.0;
        for (var i = 0; i < 16; i = i + 1) {
            let pct = (f32(i) + 0.5) / 16.0;
            let w = 4.0 * (pct - pct * pct);
            let suv = uv + to_center * pct * strength;
            let ca_s = vec2<f32>(0.004 * strength, 0.0);
            let a_col = vec3<f32>(sample_a(suv + ca_s).r, sample_a(suv).g, sample_a(suv - ca_s).b);
            let b_col = vec3<f32>(sample_b(suv + ca_s).r, sample_b(suv).g, sample_b(suv - ca_s).b);
            acc = acc + mix(a_col, b_col, dissolve) * w;
            total = total + w;
        }
        return vec4<f32>(acc / max(total, 1e-4), 1.0);
    }

    // 11 = DipToWhite (shutter flash / bright photographic transition)
    if (kind == 11u) {
        let flash = pow(sin(p * 3.14159265), 1.45);
        let base = select(sample_a(uv), sample_b(uv), p >= 0.5);
        let warm_white = vec3<f32>(1.0, 0.98, 0.93);
        return vec4<f32>(mix(base, warm_white, flash), 1.0);
    }

    // 12..13 = SlidePushLeft / SlidePushRight (eased editorial push with mild motion blur)
    if (kind == 12u) { return vec4<f32>(whip_pan(uv, p, vec2<f32>(1.0, 0.0), 0.04), 1.0); }
    if (kind == 13u) { return vec4<f32>(whip_pan(uv, p, vec2<f32>(-1.0, 0.0), 0.04), 1.0); }

    // 14 = FilmBurn (Vizvim light-leak + organic thermal celluloid overexposure burn with filmic shoulder)
    if (kind == 14u) {
        let ca = sample_a(uv);
        let cb = sample_b(uv);
        let n1 = fbm(uv * vec2<f32>(3.4, 2.6) + vec2<f32>(p * 1.6, f32(tu.extra.y) * 0.37));
        let n2 = fbm(uv * vec2<f32>(7.2, 5.4) - vec2<f32>(p * 2.1, 1.7));
        let n = mix(n1, n2, 0.35);
        let mask = smoothstep(p * 1.28 - 0.28, p * 1.28 + 0.08, n1);
        let base = mix(cb, ca, mask);
        let peak = sin(p * 3.14159265);
        let edge_l = exp(-uv.x / (0.12 + 0.34 * peak));
        let edge_r = exp(-(1.0 - uv.x) / (0.10 + 0.26 * peak)) * 0.65;
        let hotspot = smoothstep(0.30, 0.82, n) * 0.95 + (edge_l + edge_r) * 0.65;
        let burn_energy = pow(peak, 1.25) * hotspot;
        let crimson = vec3<f32>(0.92, 0.14, 0.02);
        let amber = vec3<f32>(1.00, 0.58, 0.12);
        let core = vec3<f32>(1.00, 0.92, 0.72);
        let flame = mix(
            mix(crimson, amber, clamp(burn_energy * 0.95, 0.0, 1.0)),
            core,
            smoothstep(0.85, 1.55, burn_energy),
        );
        // Filmic soft-shoulder screen blend preserves rich crimson/amber texture instead of flat white clip
        let raw = base * (1.0 - 0.35 * peak) + flame * burn_energy * 1.15;
        let out = vec3<f32>(1.0) - exp(-max(raw, vec3<f32>(0.0)) * 1.55);
        return vec4<f32>(clamp(out, vec3<f32>(0.0), vec3<f32>(1.0)), 1.0);
    }

    // 15 = AnamorphicStreakWipe (horizontal blue/amber lens streak sweeping across the cut)
    if (kind == 15u) {
        let e = ease_in_out_cubic(p);
        let wipe = smoothstep(e - 0.04, e + 0.04, uv.x);
        var out = mix(sample_b(uv), sample_a(uv), wipe);
        let dist_edge = abs(uv.x - e);
        let peak = sin(p * 3.14159265);
        let v_band = exp(-abs(uv.y - 0.5) * 4.5);
        let core = exp(-dist_edge * 22.0) * peak;
        let streak = exp(-dist_edge * 5.0) * v_band * peak;
        let flare_col = mix(vec3<f32>(0.42, 0.72, 1.0), vec3<f32>(1.0, 0.96, 0.90), core);
        out = clamp(out + flare_col * (core * 0.85 + streak * 0.75), vec3<f32>(0.0), vec3<f32>(1.0));
        return vec4<f32>(out, 1.0);
    }

    // 16 = ApertureIris (8-blade polygonal cinema iris close/open with soft bokeh edge)
    if (kind == 16u) {
        let centered = (uv - vec2<f32>(0.5, 0.5)) * vec2<f32>(aspect, 1.0);
        let ang = atan2(centered.y, centered.x);
        let blades = 8.0;
        let seg = 6.2831853 / blades;
        let poly = cos(seg * 0.5) / max(cos(ang - floor(ang / seg + 0.5) * seg), 0.35);
        let r = length(centered) / max(poly, 0.65);
        let max_r = length(vec2<f32>(aspect * 0.55, 0.55));
        if (p < 0.5) {
            let iris_r = (1.0 - ease_in_out_cubic(p * 2.0)) * max_r;
            let m = 1.0 - smoothstep(iris_r - 0.035, iris_r + 0.015, r);
            return vec4<f32>(sample_a(uv) * m, 1.0);
        }
        let iris_r = ease_in_out_cubic((p - 0.5) * 2.0) * max_r;
        let m = 1.0 - smoothstep(iris_r - 0.035, iris_r + 0.015, r);
        return vec4<f32>(sample_b(uv) * m, 1.0);
    }

    // 17 = FilmSpliceJump (archival 16mm gate jump + vertical frame line + emulsion flash)
    if (kind == 17u) {
        let peak = sin(p * 3.14159265);
        let jump_y = (hash21(vec2<f32>(floor(p * 12.0), 7.0)) - 0.5) * 0.14 * peak;
        let uv_j = vec2<f32>(uv.x, fract(uv.y + jump_y));
        var out = select(sample_a(uv_j), sample_b(uv_j), p >= 0.5);
        // Dark horizontal splice bar passing through center around p = 0.5
        let bar_y = fract(p * 1.6);
        let bar = 1.0 - smoothstep(0.015, 0.045, abs(uv.y - bar_y));
        out = out * (1.0 - bar * 0.85 * peak);
        let flash = pow(peak, 4.0) * 0.65;
        out = clamp(out + vec3<f32>(1.0, 0.86, 0.64) * flash, vec3<f32>(0.0), vec3<f32>(1.0));
        return vec4<f32>(out, 1.0);
    }

    // 18 = TapeDrop (VHS tracking band + chroma delay shear + analog dropout burst)
    if (kind == 18u) {
        let peak = sin(p * 3.14159265);
        let line_id = floor(uv.y * 120.0);
        let rnd = hash21(vec2<f32>(line_id, floor(t_sec * 30.0)));
        let band = exp(-abs(uv.y - fract(p * 1.35)) * 12.0);
        let shear = (rnd - 0.5) * 0.16 * peak * (0.4 + 1.4 * band);
        let suv = vec2<f32>(fract(uv.x + shear), uv.y);
        let ca_o = 0.012 * peak;
        let col = select(
            vec3<f32>(sample_a(suv + vec2<f32>(ca_o, 0.0)).r, sample_a(suv).g, sample_a(suv - vec2<f32>(ca_o, 0.0)).b),
            vec3<f32>(sample_b(suv + vec2<f32>(ca_o, 0.0)).r, sample_b(suv).g, sample_b(suv - vec2<f32>(ca_o, 0.0)).b),
            p >= 0.5,
        );
        let static_snow = hash21(uv * vec2<f32>(tu.params.y, tu.params.z) + vec2<f32>(t_sec * 60.0, 0.0));
        let out = mix(col, vec3<f32>(static_snow), clamp(band * peak * 0.72, 0.0, 0.85));
        return vec4<f32>(out, 1.0);
    }

    // 19 = GlitchSplit (block row displacement + RGB channel split burst)
    if (kind == 19u) {
        let peak = sin(p * 3.14159265);
        let row = floor(uv.y * 28.0);
        let r1 = hash21(vec2<f32>(row, floor(p * 18.0)));
        let disp = select(0.0, (r1 - 0.5) * 0.24 * peak, r1 > 0.45);
        let suv = vec2<f32>(fract(uv.x + disp), uv.y);
        let split = vec2<f32>(0.018 * peak, 0.0);
        let pick_b = (p + (r1 - 0.5) * 0.35) >= 0.5;
        let out = select(
            vec3<f32>(sample_a(suv + split).r, sample_a(suv).g, sample_a(suv - split).b),
            vec3<f32>(sample_b(suv + split).r, sample_b(suv).g, sample_b(suv - split).b),
            pick_b,
        );
        return vec4<f32>(out, 1.0);
    }

    // 20 = DirectionalWarp (smooth vector wave/shear warp dissolve)
    let dir = normalize(vec2<f32>(-1.0, 0.35));
    let v = dir * 0.5;
    let d = dot(uv - vec2<f32>(0.5), v);
    let m = smoothstep(-0.35, 0.0, d - (p * 1.45 - 0.35));
    let warp_a = (uv - vec2<f32>(0.5)) * (1.0 - m * 0.25) + vec2<f32>(0.5);
    let warp_b = (uv - vec2<f32>(0.5)) * (1.0 - (1.0 - m) * 0.25) + vec2<f32>(0.5);
    return vec4<f32>(mix(sample_a(warp_a), sample_b(warp_b), m), 1.0);
}
