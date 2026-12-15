#version 300 es
// Sdf 2D Poster | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-sdf-2d-poster
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;
// BROCADE • Siamese fighting fish, five inks on midnight stock.
// Single-pass study of the 2D SDF poster template. All animation derives
// from one periodic phase. Palette controls below are linear reflectances.
// @render time=3.0
#define DEBUG_MODE 0   // 0 final | 1 distance field | 5 layer masks

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Squared length.
float dot2(vec2 v) { return dot(v, v); }
float dot2(vec3 v) { return dot(v, v); }
// 2D rotation matrix. `rot2(a) * v` rotates v counter-clockwise by a radians. (cos, sin) is renormalized because GLSL ES leaves trig precision undefined: on SwiftShader and some mobile GPUs a raw cos/sin pair is far enough from unit length that rotations stop preserving distances.
mat2 rot2(float a) {
    vec2 cs = normalize(vec2(cos(a), sin(a)));
    return mat2(cs.x, cs.y, -cs.y, cs.x);
}

// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
}

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}

// ---- shader-skills library: pattern ----
// Box-filtered stripes along x with period 1 and duty cycle 0.5. Returns 0..1.
float filteredStripes(float x, float w) {
    w = max(w, 1e-4);
    float a = x + 0.5 * w, b = x - 0.5 * w;
    float ia = floor(a) * 0.5 + max(fract(a) - 0.5, 0.0);
    float ib = floor(b) * 0.5 + max(fract(b) - 0.5, 0.0);
    return (ia - ib) / w;
}

// ---- shader-skills library: sdf3d ----
// Unsigned distance to a 3D quadratic Bezier curve A-B-C; subtract a radius for a tube. Solves the closest-point cubic analytically. Falls back to a segment when the curve is straight.
float sdQuadraticBezier(vec3 pos, vec3 A, vec3 B, vec3 C) {
    vec3 a = B - A;
    vec3 b = A - 2.0 * B + C;
    vec3 c = a * 2.0;
    vec3 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) {
        vec3 pa = pos - A, ca = C - A;
        return length(pa - ca * clamp(dot(pa, ca) / dot(ca, ca), 0.0, 1.0));
    }
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: sdf2d ----
// Circle of radius r.
float sdCircle(vec2 p, float r) { return length(p) - r; }
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}
// Vesica (lens): intersection of two circles of radius r whose centers sit at (+-d, 0). Points along Y. Needs d < r.
float sdVesica(vec2 p, float r, float d) {
    p = abs(p);
    float b = sqrt(r * r - d * d);
    return ((p.y - b) * d > p.x * b) ? length(p - vec2(0.0, b))
                                     : length(p - vec2(-d, 0.0)) - r;
}
// Ellipse with semi-axes r. A fast approximation: exact zero set, a bound outside up to about 2:1 aspect, gradient above 1 inside and for flatter ellipses. Fine for fills and strokes; avoid for exact offsets.
float sdEllipse(vec2 p, vec2 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    if (k1 < 1e-8) return -min(r.x, r.y);
    return k0 * (k0 - 1.0) / k1;
}
// Unsigned distance to a quadratic Bezier curve A-B-C. Solves the closest-point cubic analytically. Falls back to a segment when the curve degenerates to a line. Float error in the cubic solve is about 1e-4.
float sdQuadraticBezier(vec2 pos, vec2 A, vec2 B, vec2 C) {
    vec2 a = B - A;
    vec2 b = A - 2.0 * B + C;
    vec2 c = a * 2.0;
    vec2 d = A - pos;
    float bb = dot(b, b);
    if (bb < 1e-10) return sdSegment(pos, A, C);
    float kk = 1.0 / bb;
    float kx = kk * dot(a, b);
    float ky = kk * (2.0 * dot(a, a) + dot(d, b)) / 3.0;
    float kz = kk * dot(d, a);
    float pp = ky - kx * kx;
    float q = kx * (2.0 * kx * kx - 3.0 * ky) + kz;
    float h = q * q + 4.0 * pp * pp * pp;
    float res;
    if (h >= 0.0) {
        h = sqrt(h);
        vec2 x = (vec2(h, -h) - q) / 2.0;
        vec2 uv = sign(x) * pow(abs(x), vec2(1.0 / 3.0));
        float t = clamp(uv.x + uv.y - kx, 0.0, 1.0);
        res = dot2(d + (c + b * t) * t);
    } else {
        float z = sqrt(-pp);
        float v = acos(clamp(q / (pp * z * 2.0), -1.0, 1.0)) / 3.0;
        float m = cos(v);
        float n = sin(v) * 1.7320508;
        vec2 t = clamp(vec2(m + m, -n - m) * z - kx, 0.0, 1.0);
        res = min(dot2(d + (c + b * t.x) * t.x), dot2(d + (c + b * t.y) * t.y));
    }
    return sqrt(res);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Linear sRGB -> Oklab (L in [0,1], a/b around [-0.4, 0.4]). Matrices from Bjorn Ottosson (public domain / MIT).
vec3 linearSrgbToOklab(vec3 c) {
    vec3 lms = c * mat3(0.4122214708, 0.5363325363, 0.0514459929,
                        0.2119034982, 0.6806995451, 0.1073969566,
                        0.0883024619, 0.2817188376, 0.6299787005);
    lms = sign(lms) * pow(abs(lms), vec3(1.0 / 3.0));
    return lms * mat3(0.2104542553, 0.7936177850, -0.0040720468,
                      1.9779984951, -2.4285922050, 0.4505937099,
                      0.0259040371, 0.7827717662, -0.8086757660);
}
// Oklab -> linear sRGB. The result can fall outside [0,1] for saturated colors, so clamp after tonemapping.
vec3 oklabToLinearSrgb(vec3 lab) {
    vec3 lms = lab * mat3(1.0, 0.3963377774, 0.2158037573,
                          1.0, -0.1055613458, -0.0638541728,
                          1.0, -0.0894841775, -1.2914855480);
    lms = lms * lms * lms;
    return lms * mat3(4.0767416621, -3.3077115913, 0.2309699292,
                      -1.2684380046, 2.6097574011, -0.3413193965,
                      -0.0041960863, -0.7034186147, 1.7076147010);
}
// Mix two linear colors in Oklab. Avoids the muddy mid-tones of RGB lerps and the hue detours of HSV.
vec3 mixOklab(vec3 a, vec3 b, float t) {
    return oklabToLinearSrgb(mix(linearSrgbToOklab(a), linearSrgbToOklab(b), t));
}

// ---- shader-skills library: tonemap ----
// Khronos PBR Neutral: leaves [0, ~0.76] almost untouched and compresses only highlights, preserving hue.
vec3 tonemapNeutral(vec3 c) {
    const float startCompression = 0.76;
    const float desaturation = 0.15;
    c = max(c, 0.0);
    float x = min(c.r, min(c.g, c.b));
    float offset = x < 0.08 ? x - 6.25 * x * x : 0.04;
    c -= offset;
    float peak = max(c.r, max(c.g, c.b));
    if (peak < startCompression) return c;
    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    c *= newPeak / peak;
    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(c, vec3(newPeak), g);
}

// ---- shader-skills library: post ----
// Antialiased fill of a 2D SDF: 1 inside, 0 outside, box-filtered across one pixel. Uses screen derivatives, so call it outside non-uniform branches and loops. For a fixed pixel size use fillAA(d, px).
float fillAA(float d) {
    float w = length(vec2(dFdx(d), dFdy(d)));
    return clamp(0.5 - d / max(w, 1e-6), 0.0, 1.0);
}
// Antialiased fill with an explicit pixel size px (e.g. 2.0 / iResolution.y for the standard uv). Safe in loops and branches.
float fillAA(float d, float px) { return clamp(0.5 - d / px, 0.0, 1.0); }
// Signal-dependent film grain: noise grows with sqrt(intensity), as photon noise does. n should be zero-mean noise (e.g. hash13(vec3(fragCoord, iFrame)) * 2 - 1). Apply in linear HDR before tonemapping.
vec3 filmGrain(vec3 col, float amount, float n) {
    return col + amount * sqrt(max(col, 0.0)) * n;
}
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: debug ----
// Distance field as contour bands: warm outside, cool inside, white zero line. Bands are 0.1 units apart.
vec3 debugDistance(float d) {
    vec3 col = (d > 0.0) ? vec3(0.9, 0.6, 0.3) : vec3(0.4, 0.7, 0.85);
    col *= 1.0 - exp(-4.0 * abs(d));
    col *= 0.8 + 0.2 * cos(TAU * d / 0.1);
    return mix(col, vec3(1.0), 1.0 - smoothstep(0.0, 0.01, abs(d)));
}

// ---- shader ----
const vec3 ink = vec3(0.006,0.007,0.014);
const vec3 milk = vec3(0.98,0.887,0.679);
const vec3 red = vec3(0.91,0.034,0.009);
const vec3 gold = vec3(0.83,0.46,0.105);
const vec3 blue = vec3(0.008,0.076,0.65);
float oval(vec2 p,float a,float b,float r) {
    return sdEllipse(rot2(-r)*p,vec2(a,b));
}
void put(inout vec3 c,vec3 paint,float d,float px) {
    c=mix(c,paint,fillAA(d,px));
}
// Distances are measured in screen-height units. The fan has its own
// curved polar grid. Radius delays the wave from root to split tip.
float fan(inout vec3 col,vec2 v,vec2 span,float opening,float phase,
          float count,float seed,float px) {
    vec2 q=v/span;
    float r=length(q);
    float a=dot(q,q)<1e-12 ? 0.0 : atan(q.y,q.x);
    float bend=0.127*sin(phase-3.5*r+seed)+0.063*sin(a*4.0+phase-5.0*r);
    a += r*(bend+0.059*sin(a*2.0-4.0*r+seed));
    float u=a/opening;
    float rays=(u*0.5+0.5)*count;
    float id=floor(rays);
    float roll=fract(rays);
    vec3 variation=hash32(vec2(id,seed));
    float radius=1.0-0.19*u*u+0.143*sin(4.0*a+seed+0.34*sin(phase))
                 +0.042*sin(12.0*a-0.5*cos(phase)+seed);
    float flute=sin(roll*3.14159265);
    float tip=radius+0.052*flute+0.064*variation.y*flute;
    float unit=min(span.x,span.y);
    tip-=0.26*smoothstep(0.76,1.0,abs(u));
    float d=max(r-tip,(abs(u)-1.0)*r*opening)*unit;
#if DEBUG_MODE == 1
    // Polar distance is local. Fold the angular error into a chord
    // near the back of the fan and fade fine cuts outside their support.
    float angleError=max(abs(a)-opening,0.0);
    float chord=r*sin(min(angleError,1.5707963));
    float bound=max(r-1.05,chord)*unit;
    float fade=max(smoothstep(1.31,1.8,r),smoothstep(0.04,0.68,angleError));
    return mix(d,bound,fade);
#endif
    if(d>0.008+px*2.0) return d;
    float rayWidth=unit*r*(2.0*opening/count);
    float rib=abs(roll-0.5)*rayWidth;
    float split=abs(abs(roll-0.5)-0.24*smoothstep(0.42,1.0,r))*rayWidth;
    float fold=0.5+0.5*sin(8.5*a-5.0*r+seed+0.7*sin(phase-3.0*r));
    float stain=r+0.12*sin(5.0*a+seed)+0.04*flute+0.09*variation.x;
    vec3 dye=mixOklab(blue,red,smoothstep(0.27,0.79,stain));
    dye*=0.19+0.81*fold;
    dye*=0.59+0.41*flute;
    dye=mix(dye,milk,smoothstep(0.988,1.21,stain)*0.96);
    dye=mix(dye,ink,0.81*fillAA(rib-0.0029,px));
    dye=mix(dye,gold,fillAA(split-0.0016,px)*smoothstep(0.26,0.69,r));
    dye*=0.83+0.17*filteredStripes(rays*4.0,px*4.0/max(px,rayWidth));
    // Broken metallic edging where two branch rays meet the trailing silk.
    float flake=gradientNoise(vec2(rays*3.7,r*47.0+seed));
    dye=mix(dye,gold,smoothstep(0.31,0.53,flake)*smoothstep(0.65,0.93,r)*0.55);
    dye=mix(ink,dye,smoothstep(0.015,0.28,r));
    put(col,ink,d-0.005,px);
    put(col,dye,d,px*1.7);
    return d;
}

// Rows follow the changing girth of the body. Choose the visible
// shingle from two staggered ranks, using the same cell for its pigment.
vec3 scales(vec2 p,float height,float px) {
    vec2 grid=vec2(p.x*16.0,p.y*18.0/(0.62+height));
    grid.x+=-4.6*p.y*p.y+0.34*sin(p.x*4.0)+0.19*sin(7.0*p.y+p.x*3.0);
    grid.x=-grid.x;
    vec2 id=floor(grid+vec2(0.46,0));
    float d=1.0;
    vec2 local=vec2(0);
    vec2 tile=vec2(0);
    for(int j=0;j<2;j++){
        float x=id.x-float(j);
        float y=floor(grid.y-0.5*mod(x,2.0)+0.5)+0.5*mod(x,2.0);
        vec2 s=grid-vec2(x,y);
        float edge=length(s*vec2(0.76,1.0))-0.705;
        if(edge<0.0||j==0){d=edge;local=s;tile=vec2(x,y);}
    }
    vec3 h=hash32(tile);
    float storm=fbm(p*vec2(2.4,4.4),4);
    float tone=p.y+0.23+0.14*storm;
    vec3 pigment=mix(ink,blue,smoothstep(0.02,0.36,tone));
    pigment=mix(pigment,milk,smoothstep(0.09,0.24,storm+p.y*0.61));
    pigment=mix(pigment,red,smoothstep(0.22,0.36,p.x-0.43*p.y+storm*1.24));
    pigment*=0.56+0.36*h.x+0.18*local.y;

    pigment=mix(ink,pigment,fillAA(d+0.031,px*13.0));
    vec3 glint=mix(vec3(0.018,0.28,0.63),gold,smoothstep(0.3,0.88,h.z));
    pigment+=glint*fillAA(abs(d+0.112)-0.046,px*14.0)*smoothstep(-0.19,0.28,local.y);
    return pigment*(0.32+0.68*smoothstep(-0.58,-0.29,p.x));
}

vec3 printFish(vec2 p,float px,float t) {
    vec3 col=mixOklab(ink,vec3(0.012,0.021,0.039),smoothstep(-1.35,1.68,p.x));
    // Small pieces of lifted foil follow two loose eddies.
    for(int i=0;i<34;i++){
        float id=float(i);
        vec3 h=hash32(vec2(id,41));
        vec2 center=i<16 ? vec2(1.08,-0.50) : vec2(-0.89,0.714);
        float a=t+6.283185*h.z;
        center+=vec2(0.88*(h.x-0.5),0.22*(h.y-0.5)+0.35*(h.x-0.5));
        center+=vec2(0.058*cos(a),0.032*sin(a));
        vec2 shard=rot2(1.3+0.3*sin(a)+h.x)*(p-center);
        float size=0.009+0.041*h.z*h.z*h.z;
        float flake=sdVesica(shard,1.34*size,1.24*size);
        put(col,gold*(0.78+0.49*sin(a)),flake,px);
    }
    vec2 q=rot2(-0.177-0.028*sin(t))*(p-vec2(0.054+0.022*cos(t),0.083+0.022*sin(t)));
    q*=1.061;
    px*=1.061;
    float lag=smoothstep(-0.61,0.93,-q.x);
    q.y-=lag*0.081*sin(t-3.5*lag);

    // Dorsal, anal and caudal membranes, back to front.
    float fins=fan(col,rot2(-0.46)*(vec2(-q.x,q.y)-vec2(-0.27,0.14)),
                   vec2(1.08,0.56),1.15,t,22.0,8.0,px);
    fins=min(fins,fan(col,rot2(0.51)*(vec2(-q.x,q.y)-vec2(-0.48,-0.11)),
                   vec2(1.085,0.515),1.15,t,24.0,4.0,px));
    fins=min(fins,fan(col,vec2(-q.x-0.405,q.y),vec2(1.046,0.789),1.66,t,33.0,1.0,px));

    // Paired pelvic streamers trail below the pectoral hinge.
    for(int i=0;i<2;i++){
        float h=float(i);
        vec2 v=q-vec2(0.642+0.112*h,-0.218);
        float w=smoothstep(0.0,0.87,length(v));
        vec2 tip=vec2(-0.832+0.17*h,-0.507-0.052*h+0.078*sin(t*2.0-h));
        float streamer=sdQuadraticBezier(v,vec2(0),vec2(-0.125,-0.55),tip);
        float width=0.037*(1.0-w)+0.002;
        fins=min(fins,streamer-width);
        put(col,ink,streamer-width-0.006,px);
        put(col,mix(red,milk,smoothstep(0.68,0.97,w)),streamer-width,px);
        put(col,gold,streamer-0.002,px);
    }
    float u=clamp((q.x+0.59)/1.82,0.0,1.0);
    float height=0.101+0.246*smoothstep(0.01,0.69,u);
    height*=1.0-0.83*smoothstep(0.74,1.049,u);
    float body=abs(q.y)-height;
    if(q.x < -0.43) body=sdEllipse(vec2(q.x+0.43,q.y),vec2(0.204,0.111));
    body=max(body,(q.x-1.194)*0.85+abs(q.y)*0.41-0.019);
    float jaw=oval(q-vec2(1.144,0.0),0.11,0.094,0.36);
    body=min(body,jaw);
    vec3 flank=ink;
    if(body<px) flank=scales(q,height,px);
    vec3 base=col;
    put(col,ink,body-0.009,px);
    put(col,flank,body,px);
    col=mix(base,col,smoothstep(-0.635,-0.342,q.x+0.024*sin(q.y*108.0)));

    // The gill cover hinges just behind the cheek. Thin nested arcs print
    // along its free edge. The jaw opens on the same respiratory beat.
    float breath=0.5+0.5*sin(t*2.0);
    vec2 g=q-vec2(0.819,0);
    vec2 oper=rot2(-0.046*breath)*(g-vec2(0,0.2))+vec2(0.021*breath,0.2);
    float plate=max(body,oval(oper,0.307,0.393,0.19));
    float stain=fbm(g*vec2(9,14),4);
    float light=smoothstep(-0.29,0.19,g.y+0.15*stain);
    vec3 enamel=mix(vec3(0.052,0.007,0.021),red,light);
    enamel=mix(enamel,milk,smoothstep(0.17,0.26,stain+0.37*g.y-0.42*g.x));
    put(col,ink,plate-0.006,px);
    put(col,enamel,plate,px);
    for(int k=0;k<6;k++){
        float j=float(k);
        float arc=oval(oper-vec2(j*0.025,0.05),0.313-j*0.014,0.38-j*0.016,0.33);
        float line=max(abs(arc)-0.0028,max(g.x+0.018,plate));
        put(col,j==1.0?gold:ink,line,px);
    }
    float cheek=oval(g-vec2(0.179,0.079),0.298,0.322,0.55);
    put(col,ink,max(body,cheek),px);
    put(col,enamel*0.91,max(body,cheek+0.011),px);
    float lip=sdQuadraticBezier(g,vec2(0.234,-0.062),vec2(0.29,-0.08-0.021*breath),vec2(0.448,0.048));
    put(col,ink,max(body,lip-0.009),px);
    put(col,gold,max(body,lip-0.002),px);
    put(col,ink,oval(g-vec2(0.319,0.074),0.018,0.007,0.51),px);

    vec2 eye=g-vec2(0.158,0.054);
    float theta=dot(eye,eye)<1e-12 ? 0.0 : atan(eye.y,eye.x);
    put(col,ink,sdCircle(eye,0.104),px);
    put(col,milk,sdCircle(eye,0.092),px);
    vec3 iris=gold*(0.54+0.34*sin(theta)+0.16*filteredStripes(5.7*theta,px*71.0));
    put(col,iris,sdCircle(eye,0.084),px);
    put(col,ink,sdCircle(eye-vec2(0.008+0.004*sin(t),0),0.057),px);
    put(col,milk,sdCircle(eye-vec2(0.033,0.034),0.014),px);
    put(col,milk,sdCircle(eye+vec2(0.017,0.046),0.005),px);

    float nearFin=fan(col,rot2(0.64+0.16*sin(t*2.0))*(vec2(-q.x,q.y)-vec2(-0.679,-0.083)),
                 vec2(0.55,0.213),0.88,t,12.0,6.0,px);
#if DEBUG_MODE == 1
    return debugDistance(min(fins,nearFin));
#elif DEBUG_MODE == 5
    return vec3(fillAA(body,px),fillAA(fins,px),fillAA(nearFin,px));
#else
    return tonemapNeutral(col);
#endif
}

void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec2 uv=(2.0*fragCoord-iResolution.xy)/iResolution.y;
    float px=2.0/iResolution.y;
    float t=6.28318530718*fract(iTime/3.0);
#if DEBUG_MODE == 0
    // Fixed rotated grid keeps the moving scale seams and fine rays stable.
    vec3 col=vec3(0.0);
    vec2 offset=vec2(0.375,0.125);
    for(int i=0;i<4;i++){
        col+=0.25*printFish(uv+px*offset,px*0.63,t);
        offset=vec2(-offset.y,offset.x);
    }
    // Fixed paper tooth and dither preserve an exact three-second cycle.
    col=filmGrain(col,0.028,hash12(fragCoord)*2.0-1.0);
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1);
#else
    fragColor=vec4(printFish(uv,px,t),1);
#endif
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
