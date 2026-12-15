#version 300 es
// Noise Progression | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-noise-progression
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
// Ten noise studies, matching the learning progression in references/noise-use-cases.md.
// Top row, left to right: Perlin-style gradient, Voronoi borders, simplex, fBm, domain warp.
// Bottom row: smooth value, Worley F1/F2, ridged, billow, hybrid terrain height.
// Base noise and layered noise deliberately look different: a single octave is not a cloud texture.
// @render time=2.0
#define DEBUG_MODE 0 // 0 material + grayscale section | 3 tile IDs | 5 unclipped scalar false color

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;
// Clamp to [0,1].
float saturate(float x) { return clamp(x, 0.0, 1.0); }
vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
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
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
}
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// 2D value noise with analytic derivatives. Returns vec3(value, d/dx, d/dy).
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k3 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
                du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}
// 2D value noise.
float valueNoise(vec2 p) { return valueNoiseD(p).x; }
// 3D value noise.
float valueNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(hash13(i + vec3(0, 0, 0)), hash13(i + vec3(1, 0, 0)), u.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}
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
// 2D simplex noise with analytic gradient. Returns vec3(value, d/dx, d/dy). Sums three radial kernels (0.5 - r^2)^4 on a triangular lattice instead of blending four square-cell corners, so it has fewer axis-aligned artifacts than gradientNoise. rotation (radians) spins every lattice gradient: animating it gives flow noise that churns in place instead of sliding (Perlin and Neyret 2001). Scaled so |value| <= 1 exactly.
vec3 simplexNoiseD(vec2 p, float rotation) {
    const float SKEW = 0.36602540378;     // (sqrt(3) - 1) / 2: square lattice -> triangle lattice
    const float UNSKEW = 0.21132486541;   // (3 - sqrt(3)) / 6
    vec2 cell = floor(p + (p.x + p.y) * SKEW);
    vec2 d0 = p - cell + (cell.x + cell.y) * UNSKEW;
    vec2 o = (d0.x > d0.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);   // which of the cell's two triangles holds p
    vec2 corners[3] = vec2[3](cell, cell + o, cell + 1.0);
    vec2 offsets[3] = vec2[3](d0, d0 - o + UNSKEW, d0 - 1.0 + 2.0 * UNSKEW);
    mat2 spin = rot2(rotation);
    vec3 sum = vec3(0.0);
    for (int k = 0; k < 3; k++) {
        vec2 d = offsets[k];
        float t = max(0.5 - dot(d, d), 0.0);
        vec2 g = spin * latticeGradient(corners[k]);
        float gd = dot(g, d);
        float t3 = t * t * t;
        // value t^4 (g.d); gradient t^4 g - 8 t^3 (g.d) d
        sum += vec3(t3 * t * gd, t3 * t * g - 8.0 * t3 * gd * d);
    }
    return 99.2 * sum;   // 1 / max over the simplex of sum t^4 |d|
}
vec3 simplexNoiseD(vec2 p) { return simplexNoiseD(p, 0.0); }
// 2D simplex noise.
float simplexNoise(vec2 p) { return simplexNoiseD(p, 0.0).x; }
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
// Ridged multifractal: inverted |noise| creates sharp crests; each octave is weighted by the previous one, so detail gathers along ridges.
float ridgedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = 1.0 - abs(gradientNoise(p) * 1.4);
        n *= n;
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 2.0, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return sum / max(norm, 1e-8);
}
// Billowy multifractal: |noise| per octave makes puffy rounded lobes split by sharp creases (the inverse of ridgedFbm). Each octave is weighted by the previous one, so detail gathers on the lobes while the creases stay clean.
float billowFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = abs(gradientNoise(p) * 1.4);
        n = n * (2.0 - n);   // round the lobe tops, keep the creases sharp
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 1.5, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return sum / max(norm, 1e-8);
}
float billowFbm(vec3 p, int octaves) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 0.5, weight = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        float n = min(abs(gradientNoise(p)) * 1.4, 1.0);
        n = n * (2.0 - n);
        sum += amp * n * weight;
        norm += amp;
        weight = clamp(n * 1.5, 0.0, 1.0);
        amp *= 0.5;
        p = 2.01 * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
}
// Two-level domain warp f(p + s*r), r = fbm(p + s*q), q = fbm(p). Writes the intermediate warp vectors so they can drive color. Cost is 5 fBm calls.
float warpedFbm(vec2 p, float strength, int octaves, out vec2 q, out vec2 r) {
    q = vec2(fbm(p, octaves), fbm(p + vec2(3.1, 7.4), octaves));
    r = vec2(fbm(p + strength * q + vec2(9.7, 2.6), octaves),
             fbm(p + strength * q + vec2(6.3, 1.9), octaves));
    return fbm(p + strength * r, octaves);
}
// Cellular (Worley/Voronoi) noise. Returns vec4(F1, F2, nearestCell.xy). F1 = distance to nearest feature point, F2 = second nearest. nearestCell is integer-valued, so hash it for per-cell randomness. jitter in [0,1] (0 = regular grid). Searches 3x3 cells. F2 can be slightly off at jitter 1.
vec4 voronoi(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    float f1 = 8.0, f2 = 8.0;
    vec2 nearest = vec2(0.0);
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < f1) { f2 = f1; f1 = d; nearest = ip + g; }
        else if (d < f2) { f2 = d; }
    }
    return vec4(sqrt(f1), sqrt(f2), nearest);
}
// Exact distance to Voronoi cell borders, found in two passes: nearest point, then nearest bisector. Returns vec3(borderDistance, vectorToNearestPoint). Unlike F2-F1, the border distance is a true distance, so lines have constant width.
vec3 voronoiBorder(vec2 p, float jitter) {
    vec2 ip = floor(p), fp = fract(p);
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++)
    for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    md = 8.0;
    for (int j = -2; j <= 2; j++)
    for (int i = -2; i <= 2; i++) {
        vec2 g = mg + vec2(float(i), float(j));
        vec2 r = g + jitter * hash22(ip + g) - fp;
        if (dot2(mr - r) > 1e-5) {
            md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
        }
    }
    return vec3(md, mr);
}
// Bounded hybrid terrain recipe: broad gradient fBm, warped ridged detail and cellular breakup. This is an artistic composition, not Musgrave's named hybrid-multifractal algorithm. Coordinates are warped before all three fields are sampled; octaves is clamped to [1, FBM_MAX_OCTAVES].
float hybridTerrainHeight(vec2 p, int octaves) {
    int count = clamp(octaves, 1, FBM_MAX_OCTAVES);
    vec2 warp = vec2(fbm(p * 0.35, count), fbm(p * 0.35 + vec2(19.1, -7.3), count));
    vec2 q = p + 0.8 * warp;
    float broad = 0.5 + 0.5 * fbm(q * 0.45, count);
    float ridges = ridgedFbm(q * 1.7, count);
    float cells = 1.0 - clamp(voronoi(q * 2.5, 0.75).x, 0.0, 1.0);
    return clamp(0.45 * broad + 0.45 * ridges + 0.10 * cells, 0.0, 1.0);
}

// ---- shader-skills library: sdf3d ----
// Axis-aligned box with half-extents b.
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// ---- shader-skills library: sdf2d ----
// Axis-aligned rectangle with half-extents b.
float sdBox(vec2 p, vec2 b) {
    vec2 d = abs(p) - b;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Cosine palette a + b * cos(2 pi (c t + d)). Output is display-like (sRGB-ish), so decode it for albedo. Integer c values loop seamlessly over t in [0,1].
vec3 cosinePalette(float t, vec3 a, vec3 b, vec3 c, vec3 d) {
    return a + b * cos(TAU * (c * t + d));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float SCALE = 5.0;
const int OCTAVES = 5;

// DRIFT controls the traverse of the measurement section and cloud advection.
const float DRIFT = 0.21;
const float RELIEF = 1.0; // zero for the unshelled grayscale field

const float R = 83.0;

float noiseStudy(int id, vec2 p, float px) {
    if (id == 0) return 0.5 + 0.7 * gradientNoise(p);
    if (id == 1) return 1.0 - smoothstep(0.0, 0.13 + px, voronoiBorder(p, 0.85).x);
    if (id == 2) return 0.5 + 0.5 * simplexNoise(p);
    if (id == 3) return 0.5 + 0.5 * fbm(p, OCTAVES);
    if (id == 4) {
        vec2 q, r;
        float f = warpedFbm(p * 0.6, 1.5, 3, q, r);
        return 0.5 + 0.5 * sin(p.x * 2.0 + 6.0 * f);
    }
    if (id == 5) return valueNoise(p);
    if (id == 6) {
        vec4 cell = voronoi(p, 0.85);
        return saturate(1.8 * (cell.y - cell.x));
    }
    if (id == 7) return ridgedFbm(p, OCTAVES);
    if (id == 8) return billowFbm(p, OCTAVES);
    return hybridTerrainHeight(p, OCTAVES);
}

// Four by seven edge lettering, packed one nibble per scanline.
const int alphabet[27] = int[27](
    0,0x699F999,0xE99E99E,0x7988887,0xE99999E,0xF88E88F,0xF88E888,
    0x788B997,0x999F999,0xE44444E,0x1111196,0x99ACA99,0x888888F,0x6FF9999,
    0x9DDBB99,0x6999996,0xE99E888,0x69999B7,0xE99EA99,0x788611E,0xF444444,
    0x9999996,0x9999966,0x99999F6,0x9966699,0x9996444,0xF11248F);
const int digits[10] = int[10](0x6999996,0x4C4444E,0x691248F,0xE11611E,0x99F1111,
    0xF88E11E,0x688E996,0xF112244,0x6996996,0x6997116);
const int labels[80] = int[80](
    7,18,1,4,9,5,14,20 /* GRADIENT */,
    22,15,18,15,14,15,9,0 /* VORONOI */,
    19,9,13,16,12,5,24,0 /* SIMPLEX */,
    6,2,13,0,0,0,0,0 /* FBM */,
    23,1,18,16,0,0,0,0 /* WARP */,
    22,1,12,21,5,0,0,0 /* VALUE */,
    23,15,18,12,5,25,0,0 /* WORLEY */,
    18,9,4,7,5,4,0,0 /* RIDGED */,
    2,9,12,12,15,23,0,0 /* BILLOW */,
    8,25,2,18,9,4,0,0 /* HYBRID */);

float lettering(vec2 uv, int id, float pixel) {
    vec2 p = uv / 1.55;
    int k = int(floor(p.x/6.0));
    int letter = k < 3 ? 0 : labels[8*id+clamp(k-3,0,7)];
    int glyph = alphabet[letter];
    if (k == 0) glyph = digits[(id+1)/10];
    if (k == 1) glyph = digits[(id+1)%10];
    if (k < 0 || k == 2 || k > 10) return 0.0;
    // Integrate the illuminated area of nearby dots for small previews.
    p.x -= float(k)*6.0;
    float w = max(0.55,pixel/1.55);
    float ink = 0.0;
    for (int j=-1;j<=1;j++) for (int i=-1;i<=1;i++) {
        ivec2 b = ivec2(floor(p))+ivec2(i,j);
        if (b.x<0 || b.x>=5 || b.y<0 || b.y>=7) continue;
        int bit = (glyph >> (4*b.y+max(0,3-b.x))) & 1;
        if (b.x == 4) bit = 0;
        // M and W need a fifth column for the centre stroke.
        if (letter == 13 || letter == 23) {
            int row = letter == 13 ? 6-b.y : b.y;
            int mask = row == 0 ? 10 : (row < 4 ? 21 : 17);
            if (letter == 13) mask = row == 1 ? 27 : (row == 2 ? 21 : 17);
            bit = (mask >> b.x) & 1;
        }
        vec2 a = p-vec2(b);
        vec2 area = max(vec2(0.0),min(a+0.5*w,1.0)-max(a-0.5*w,0.0));
        ink += float(bit)*area.x*area.y;
    }
    return ink/(w*w);
}

float aa(float d,float px) { return 1.0-smoothstep(-0.58*px,0.58*px,d); }

float bell(float x) { return exp(-x*x); }
float shape(vec2 p) {

    return sdBox(p,vec2(R-12.0))-12.0;
}

// Reflected soft boxes in a dark studio. The long warm key moves on a boom.
vec3 studio(vec3 r,float blur,float boom) {
    float x = r.x+0.34*r.y+0.46-boom;
    float y = r.y-0.46;
    float broad = bell(x/(0.17+blur))*bell(y/0.84);
    float strip = bell((x+0.34)/(0.045+blur))*bell(y/0.77);
    float rim = bell((r.x+0.34*r.y-0.76)/(0.12+blur))*bell((r.y+0.15)/0.66);
    return vec3(0.042,0.049,0.062)+vec3(1.0,0.89,0.71)*(2.2*broad+2.8*strip)
         + vec3(0.55,0.78,1.0)*1.75*rim+0.26*bell((r.y+0.86)/0.14);
}

vec2 domain(int id,vec2 q) {
    vec2 p = (0.5+q/(2.0*R))*SCALE+vec2(1.23,4.56);
    if (id==8) p -= DRIFT*(iTime-2.0)*vec2(0.58,0.19);
    return p;
}

// Four corners of the footprint provide a low-pass gradient. Use the same
// scalar as the plot. No secondary texture decides the large-scale structure.
vec3 specimen(int id,vec2 q,float d,float px,float boom) {
    vec2 p = domain(id,q);
    float w = px*SCALE/(2.0*R);
    float f = noiseStudy(id,p,w);
#if DEBUG_MODE == 3
    return cosinePalette(float(id)/10.0,vec3(0.5),vec3(0.4),vec3(1.0),vec3(0.0,0.3,0.6));
#elif DEBUG_MODE == 5
    return vec3(max(f,0.0),max(-f,0.0),max(f-1.0,0.0));
#else
    if (RELIEF<=0.0) return vec3(saturate(f));
    float h = max(0.021,0.51*w);
    vec2 v = vec2(h,-h);
    float a = noiseStudy(id,p+v.xx,w), b = noiseStudy(id,p+v.yx,w);
    float c = noiseStudy(id,p+v.xy,w), e = noiseStudy(id,p+v.yy,w);
    vec2 slope = vec2(a+c-b-e,a+b-c-e)/(4.0*h);
    f = mix(f,(a+b+c+e)*0.25,0.44);
    float fine = fbm(p*7.1,3);
    float grain = valueNoise(p*27.0);
    vec2 pores = vec2(gradientNoise(p*14.0),gradientNoise(p*18.0+9.2));
    vec3 base = vec3(0.0), metal = vec3(0.0);
    float gloss = 0.06, rough = 0.08, depth = 0.3, ao = 1.0;
    float brush = valueNoise(vec2(q.x*0.042,q.y*1.3+q.x*0.15));
    if (id==0) { // Hammered brass, with a fine directional polish
        metal = vec3(0.95,0.49,0.135)*(0.74+0.22*brush);
        depth = 0.75;
        slope.y += 0.052*(brush-0.5);
        rough = 0.073;
    } else if (id==1) { // Fired celadon with raised gold repairs
        float gold = smoothstep(0.60,0.86,f+0.23*fine);
        base = mix(vec3(0.015,0.085,0.088),vec3(0.18,0.53,0.41),
                   smoothstep(-0.36,0.41,fbm(p*1.6,4)+0.28*fine))*(1.0-gold);
        metal = vec3(1.0,0.54,0.13)*gold;
        depth = 0.066;
        gloss = 0.13;
        ao = 1.0-0.7*bell((f-0.46)*6.0);
    } else if (id==2) { // Heat oxide on peened titanium
        metal = 0.32+0.25*cos(vec3(1.1,2.1,3.4)+f*6.2+fine*0.31);
        depth = 0.24;
        rough = 0.10;
        metal *= 0.78+0.32*grain;
    } else if (id==3) { // Verdigris preferentially collects in copper pits
        float patina = 1.0-smoothstep(0.42,0.52,f+fine*0.12);
        base = mix(vec3(0.014,0.089,0.093),vec3(0.16,0.62,0.44),grain)*patina;
        metal = vec3(0.94,0.34,0.15)*(1.0-patina);
        rough = 0.072+0.23*patina;
        depth = 0.125;
        slope += pores*patina*0.8;
        metal *= 0.64+0.45*brush;
        ao = 0.48+0.52*smoothstep(0.24,0.58,f);
    } else if (id==4) { // Honed marble with graphite and ochre seams
        float vein = smoothstep(0.68,0.96,f+0.13*fine);
        base = mix(vec3(0.88,0.81,0.70)*(1.0-0.56*f+0.18*fine),
                   vec3(0.033,0.043,0.051),vein);
        base += vec3(0.34,0.146,0.022)*bell((f-0.74)*23.0);
        depth = 0.003;
        slope += vec2(20.0*gradientNoise(p*0.45),18.0*gradientNoise(p*0.3+3.2));
        gloss = 0.085;
    } else if (id==5) { // Routing through laminated birch exposes glue lines
        float ply = f*10.0+fine*0.09;
        float seam = abs(fract(ply)-0.5);
        float fibre = valueNoise(p*vec2(1.8,29.0));
        base = mix(vec3(0.24,0.061,0.014),vec3(0.94,0.56,0.24),
                   0.55+0.25*sin(3.14159*ply)+0.35*(fibre-0.5));
        base *= 1.0-0.72*bell(seam/(0.06+length(slope)*w*3.6));
        depth = 0.68;
        gloss = 0.023;
    } else if (id==6) { // Embossed oxblood hide, compressed between scales
        float top = smoothstep(0.0,0.41,f);
        base = mix(vec3(0.018,0.004,0.002),vec3(0.38,0.078,0.026),top);
        base *= 0.6+0.64*grain+0.38*fine;
        slope += pores*0.78;
        depth = 0.27*(1.0-0.78*top);
        float pore = voronoi(p*12.5,0.81).x;
        base *= 0.71+0.42*smoothstep(0.03,0.32,pore);
        gloss = 0.09*top;
        ao = 0.25+0.75*top;
    } else if (id==7) { // Wind-scoured rock and retained snow
        float snow = smoothstep(0.53,0.68,f+fine*0.22-0.06*length(slope));
        base = mix(vec3(0.16,0.123,0.093)*(0.6+grain),vec3(0.89,0.95,1.0),snow);
        depth = 0.92;
        // Horizon occlusion toward the light, over three different baselines.
        vec2 sun = normalize(vec2(-1.1+boom,0.84));
        float horizon = 0.0;
        for (int j=1;j<=3;j++) {
            float dist = 0.067*float(j*j);
            horizon = max(horizon,(ridgedFbm(p+sun*dist,OCTAVES)-f)/dist);
        }
        ao = (0.28+0.72*f)*(1.0-0.55*smoothstep(0.32,1.55,horizon));
        gloss = 0.018;
    } else if (id==8) { // Sunlit cumulus over the sea
        // Optical thickness through an uneven cloud deck. Integrate from sea
        // to cloud top, attenuating the direct beam with up-sun samples.
        vec2 sun = normalize(vec2(-1.1+boom,0.84));
        float nearTop = billowFbm(p+sun*0.096,OCTAVES);
        float farTop = billowFbm(p+sun*0.26,OCTAVES);
        float cloudShadow = billowFbm(p+sun*0.45,OCTAVES);
        base = vec3(0.016,0.104,0.194)*(1.0-0.76*smoothstep(0.08,0.37,cloudShadow));
        for (int j=0;j<10;j++) {
            float z = float(j)*0.076;
            float density = smoothstep(z+0.06,z+0.27,f+0.044*fine);
            float extinction = max(nearTop-z-0.07,0.0)+max(farTop-z-0.17,0.0);
            vec3 scatter = vec3(0.29,0.39,0.54)+vec3(1.0,0.94,0.82)*exp(-6.0*extinction);
            base = mix(base,scatter,0.52*density);
        }
        depth = 0.13*smoothstep(0.10,0.47,f);
        gloss = 0.0;
    } else { // Flood the hybrid relief, with shallow sand and a forest canopy
        float z = f-0.519-0.010*sin(iTime*1.14);
        base = mix(vec3(0.006,0.048,0.105),vec3(0.034,0.56,0.56),smoothstep(-0.12,0.0,z));
        base = mix(base,vec3(0.94,0.78,0.48),smoothstep(-0.016,0.001,z));
        float land = smoothstep(0.002,0.035,z+fine*0.023);
        base = mix(base,vec3(0.095,0.25,0.066)*(0.39+grain+fine),land);
        float wave = sin(84.0*z-2.2*iTime+fine);
        base += vec3(0.24,0.29,0.26)*bell((z+0.027)*44.0)*smoothstep(0.1,1.0,wave);
        depth = 0.76*land;
        gloss = 0.044*(1.0-land);
    }
    vec2 edge = vec2(shape(q+vec2(0.5,0))-shape(q-vec2(0.5,0)),
                     shape(q+vec2(0,0.5))-shape(q-vec2(0,0.5)));
    float bevel = smoothstep(-4.4,0.3,d);
    // A fine lapped shoulder catches the rim light before the edge rolls away.
    float lip = bell((d+2.9)/0.64);
    metal += lip*vec3(0.32,0.30,0.25);
    base *= 1.0-0.35*bevel;
    vec3 n = normalize(vec3(mix(-slope*depth*RELIEF+pores*0.022,edge*1.6,bevel),1));
    vec3 l = normalize(vec3(-1.1+boom,0.84,0.49));
    vec3 env = studio(reflect(vec3(0,0,-1),n),rough,boom);
    vec3 diffuse = vec3(0.088,0.134,0.204)+vec3(1.16,1.05,0.86)*max(dot(l,n),0.0);
    vec3 radiance = (base*diffuse+(metal+gloss+0.32*bevel)*env)*ao;
    return linearToSrgb(radiance/(0.70+0.82*radiance));
#endif
}

// The plotted ordinate is literally noiseStudy at the position of the two
// index tabs. Closest point on each line segment keeps steep edges connected.
float sectionValue(int id,vec2 q,float px) {
    vec2 p = domain(id,q);
    float footprint = px*SCALE/(2.0*R);
    float f = noiseStudy(id,p,footprint);
    // The doubly warped trace has fine cusps. Integrate a narrow band
    // across the moving section so a subpixel fold cannot flash on its own.
    if (id==4) {
        vec2 dy = vec2(0.0,0.53*footprint);
        f = 0.5*f+0.25*(noiseStudy(id,p+dy,footprint)+noiseStudy(id,p-dy,footprint));
    }
    return 31.0*f;
}

float profile(int id,vec2 q,float y,float px) {
    float dx = max(0.85,px);
    float x = (floor(q.x/dx)-1.0)*dx;
    vec2 a = vec2(x,sectionValue(id,vec2(x,y),px));
    float nearLine = 100.0;
    for (int j=0;j<3;j++) {
        x += dx;
        vec2 b = vec2(x,sectionValue(id,vec2(x,y),px));
        vec2 ab = b-a;
        nearLine = min(nearLine,length(q-a-ab*saturate(dot(q-a,ab)/dot(ab,ab))));
        a = b;
    }
    return aa(nearLine-0.72,px);
}

void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec2 sheet = fragCoord/iResolution.xy*vec2(960,540);
    float px = max(960.0/iResolution.x,540.0/iResolution.y);
    vec2 pitch = vec2(192,270);
    ivec2 tile = ivec2(floor(sheet/pitch));
    int id = tile.x+(1-tile.y)*5;
    vec2 q = mod(sheet,pitch)-0.5*pitch-vec2(0,39);
    float boom = 0.32*sin(0.93*iTime-1.55);
    float y = R*0.55*sin((iTime-2.0)*DRIFT*1.64);
    float d = shape(q);
    float shadow = shape(q-vec2(4.6-4.0*boom,-8.0));
    float m = valueNoise(sheet*vec2(0.05,0.65));
    vec3 col = vec3(0.102,0.129,0.148)*(0.85+0.14*m+0.24*fbm(sheet*0.017,4));
    col *= 0.16+0.84*smoothstep(-5.0,10.0,shadow);
    float side = shape(q+vec2(0,5.0));
    // Brushed mounting shoe, a dark gasket, then the thin chamfer below it.
    float end = smoothstep(65.0,83.0,abs(q.x));
    vec3 shoe = vec3(0.42,0.35,0.25)*(0.40+0.11*m+0.38*end);
    shoe *= (0.42+0.58*smoothstep(0.45,2.6,d))*(0.55+0.45*bell((side+1.3)/0.65));
    col = mix(col,shoe,aa(side,px));
    if (d<px) col = mix(col,specimen(id,q,d,px,boom),aa(d,px));
    vec3 ink = vec3(0.99,0.70,0.34);
    float tab = abs(q.x)-R-2.0;
    float arrow = max(1.55*abs(q.y-y)-tab,tab-5.6);
    col = mix(col,ink,aa(arrow,px));
    float type = lettering(q+vec2(81,112),id,px);
    vec2 tick = q-vec2(50,-106);
    float ticks = aa(sdBox(vec2(mod(tick.x+3.5,7.0)-3.5,tick.y),vec2(1.3,3.5)),px);
    ticks *= step(-3.5,tick.x)*step(tick.x,7.0*float(tile.x)+3.5);
    col = mix(col,vec3(0.96,0.92,0.82),max(type,ticks));
    vec2 g = q+vec2(0,155);
    if (abs(g.x)<R && abs(g.y-15.5)<19.0) {
        float period = 2.0*R/max(SCALE,0.01);
        float grid = min(abs(mod(g.x+R+0.5*period,period)-0.5*period),abs(mod(g.y+7.75,15.5)-7.75));
        col += 0.11*aa(grid-0.42,px);
        col = mix(col,ink,profile(id,g,y,px));
    }
#if DEBUG_MODE == 0
    if (RELIEF>0.0) {
        // Lens falloff across the entire tray, with fill from camera right.
        vec2 lens = (sheet-vec2(460,292))/vec2(608,440);
        col *= 1.07-0.19*dot(lens,lens);
    }
#endif
    fragColor = vec4(col+ditherTPDF(fragCoord,iFrame),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
