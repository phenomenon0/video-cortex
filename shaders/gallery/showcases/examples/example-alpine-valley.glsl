#version 300 es
// Alpine Valley | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-alpine-valley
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
// Alpine valley: designed lowland corridor, multiscale ridges, snow accumulation, strata and aerial depth.
// A heightfield cannot make overhangs. The controlled valley is not a drainage/erosion simulation.
// @render time=0.0
// @variant DEBUG_MODE=1
// @variant DEBUG_MODE=2
// @variant DEBUG_MODE=3
// @variant DEBUG_MODE=4
#define DEBUG_MODE 0 // 0 beauty | 1 elevation | 2 normal | 3 grass/rock/snow | 4 steps

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
const float TAU = 6.28318530717959;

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
// Screen-filtered 2D fBm with the same spectrum as fbm(p, octaves). Pass the pixel width in input lattice cells. Each octave fades between 4 and 2 pixels per cell. Unresolved bands contribute their mean (zero).
float fbmLod(vec2 p, int octaves, float footprint) {
    int count = clamp(octaves, 0, FBM_MAX_OCTAVES);
    if (count == 0) return 0.0;
    float width = max(footprint, 0.0);
    float sum = 0.0, amplitude = 1.0;
    const mat2 rotation = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= count || width >= 0.5) break;
        float keep = 1.0 - smoothstep(0.25, 0.5, width);
        sum += amplitude * keep * gradientNoise(p);
        p = 2.01 * (rotation * p) + vec2(17.13, -3.71);
        amplitude *= 0.5;
        width *= 2.01;
    }
    // Normalize by the requested spectrum so removing detail never boosts the remaining bands.
    return 1.4 * sum / (2.0 * (1.0 - exp2(-float(count))));
}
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
// Terrain fBm where each octave is damped by the accumulated slope, so detail settles in valleys and steep slopes stay smooth. This gives an eroded look without simulation.
float erodedFbm(vec2 p, int octaves) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float h = 0.0, amp = 0.5;
    vec2 slope = vec2(0.0);
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        vec3 n = gradientNoiseD(p);
        slope += n.yz;
        h += amp * n.x / (1.0 + dot(slope, slope));
        amp *= 0.5;
        p = 2.0 * (octaveRotation * p);
    }
    return 2.0 * h;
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

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Soft shadow toward a light along unit rd. k controls sharpness (k is about 1 / light angular size: 8 soft, 32 hard). Uses the "closest approach between samples" estimate, which removes banding from sharp-cornered occluders. Returns 0 (full shadow) .. 1 (lit).
float softShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    float ph = 1e10;
    for (int i = ZERO; i < 64; i++) {
        float h = map(ro + rd * t).x;
        if (h < 0.0001) return 0.0;
        float y = h * h / (2.0 * ph);
        float d = sqrt(max(h * h - y * y, 0.0));
        res = min(res, k * d / max(t - y, 1e-4));
        ph = h;
        t += clamp(h, 0.005, 0.5);
        if (res < 0.001 || t > tmax) break;
    }
    res = clamp(res, 0.0, 1.0);
    return res * res * (3.0 - 2.0 * res);
}

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
}
// GGX / Trowbridge-Reitz normal distribution. alpha = roughness^2.
float distributionGGX(float NoH, float alpha) {
    float a2 = alpha * alpha;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}
// Height-correlated Smith visibility. Already contains the 1 / (4 NoL NoV) term.
float visibilitySmithGGX(float NoV, float NoL, float alpha) {
    float a2 = alpha * alpha;
    float gv = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float gl = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(gv + gl, 1e-6);
}
// Microfacet specular for one light: pi * D * V * F * NoL (artist units). roughness is perceptual, in [0,1].
vec3 specularGGX(vec3 n, vec3 v, vec3 l, float roughness, vec3 f0) {
    vec3 h = normalize(v + l);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    float NoV = max(dot(n, v), 1e-4);
    float NoH = clamp(dot(n, h), 0.0, 1.0);
    float VoH = clamp(dot(v, h), 0.0, 1.0);
    float alpha = max(roughness, 0.045);
    alpha *= alpha;
    return PI * distributionGGX(NoH, alpha) * visibilitySmithGGX(NoV, NoL, alpha) * fresnelSchlick(VoH, f0) * NoL;
}
// Complete metallic-roughness shading for one light (diffuse + specular, NoL included, artist units). Multiply by light color and shadow. Keep albedo around 0.05-0.7 (linear); brighten lights, not albedo.
vec3 shadePBR(vec3 n, vec3 v, vec3 l, vec3 albedo, float roughness, float metallic) {
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    float NoL = clamp(dot(n, l), 0.0, 1.0);
    vec3 F = fresnelSchlick(max(dot(n, v), 0.0), f0);
    vec3 diffuse = albedo * (1.0 - metallic) * (1.0 - F) * NoL;
    return diffuse + specularGGX(n, v, l, roughness, f0);
}
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: volume ----
// Analytic height fog for density a * exp(-b * y) along the ray segment [0, t]. Thick near the ground, thin above. Returns the fog amount in [0,1].
float heightFog(vec3 ro, vec3 rd, float t, float a, float b) {
    if (a <= 0.0 || t <= 0.0) return 0.0;
    // Integrate from the denser end so the exponential in the ratio never grows.
    float rise = t * rd.y * b;
    float x = abs(rise);
    float mean = x < 0.01 ? 1.0 - x * (0.5 - x / 6.0) : (1.0 - exp(-x)) / x;
    float peak = a * exp(-ro.y * b - min(rise, 0.0));
    return 1.0 - exp(-peak * t * mean);
}

// ---- shader-skills library: atmosphere ----
// Cheap analytic sky: horizon-to-zenith gradient, darker ground below the horizon, sun glow lobes. Returns linear radiance (roughly 0-2; the glow can exceed 1 near the sun).
vec3 simpleSky(vec3 rd, vec3 sunDir) {
    float y = max(rd.y, 0.0);
    vec3 zenith = vec3(0.12, 0.28, 0.62);
    vec3 horizon = vec3(0.62, 0.74, 0.88);
    vec3 col = mix(horizon, zenith, pow(y, 0.5));
    col = mix(col, vec3(0.28, 0.26, 0.24), 1.0 - smoothstep(-0.08, 0.0, rd.y));
    float mu = max(dot(rd, sunDir), 0.0);
    col += vec3(1.0, 0.75, 0.45) * (0.25 * pow(mu, 8.0) + 0.6 * pow(mu, 64.0) + 2.0 * pow(mu, 512.0));
    return col;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader-skills library: debug ----
// Heat ramp for a value in [0,1]: black, blue, magenta, orange, yellow, white.
vec3 debugHeat(float t) {
    t = clamp(t, 0.0, 1.0);
    return clamp(vec3(1.5 * t, 1.6 * t * t * t - 0.1, 0.9 * sin(PI * t) + 0.2 * t * t), 0.0, 1.0);
}

// ---- shader ----
const vec3 ALPINE_SUN=normalize(vec3(-0.98,0.205,-0.23));
const float SNOW_ALTITUDE=1.9;
const float FAR_DISTANCE=70.0;
const int ALPINE_TRACE_STEPS=320;
const float WATER=0.18;
const float LENS=1.84;


// The low run of the stream opens out into a tarn at the foot of the cirque.
float channel(vec2 p) {
    float bend=0.92*sin(0.49*p.y)+0.47*sin(0.86*p.y+2.0);
    float lake=smoothstep(-8.0,4.0,p.y);
    return abs(p.x-bend)-0.48-2.65*lake-0.4*sin(p.y*0.77);
}
float alpineValleyMask(float x){return 1.0-exp(-0.045*x*x);}

// Folded rock spines with a steep scarp and a longer dip slope.
float spine(vec2 q,vec4 slope) {
    return max(q.x*slope.x,-q.x*slope.y)+max(q.y*slope.z,-q.y*slope.w);
}
float massif(vec2 p) {
    vec2 q=p-vec2(6.0,-23.5);
    float horn=14.8-spine(vec2(q.x-0.36*q.y,q.y),vec4(0.87,1.82,0.95,1.3));
    float shoulder=10.3-spine(vec2(q.x+0.59*q.y-8.5,q.y-3.5),vec4(0.55,1.33,0.75,1.0));
    float saddle=7.8-length((p+vec2(8,28))*vec2(0.47,0.88));
    float west=8.6-spine(p+vec2(17,12),vec4(0.63,1.2,0.77,0.48));
    return max(0.0,max(max(horn,shoulder),max(saddle,west)));
}
float sideSlope(vec2 p) {
    float x=p.x+1.9*sin(p.y*0.42+0.6);
    return alpineValleyMask(max(0.0,abs(x)-2.45));
}
float alpineCeiling(vec2 p) {
    float bound=max(sideSlope(p)*1.8,massif(p)+3.7*smoothstep(0.0,1.0,-p.y+5.0));
    return WATER+0.66+bound+4.7*min(1.0,bound*0.6);
}
bool alpineMayHit(vec3 p) {
#ifdef ALPINE_CACHE
    return true;
#else
    return p.y<=alpineCeiling(p.xz);
#endif
}
float alpineHeight(vec2 p) {
    float side=sideSlope(p);
    vec2 faults=vec2(fbm(p*0.22,4),fbm(p*0.37+4.3,4));
    float ridge=massif(p+faults*1.1);
    float bank=smoothstep(-0.46,0.83,channel(p)+0.55*fbm(p*1.26,4));
    float base=max(ridge,side*(0.91+0.87*fbm(p*0.105,4)));
    // Lower the outlet across the foothills to keep the basin connected.
    float plain=WATER-0.19+bank*(0.34+0.29*fbm(p*0.7,5));
    float h=plain+0.055*fbm(p*4.0,4);
    float outlet=smoothstep(-0.34,1.80,channel(p));
    base*=mix(outlet,1.0,smoothstep(1.0,3.5,ridge));
    if(base<=0.0)return h;
    // Runoff cuts grooves down the strike of the main buttress. Broad
    // deformation carries the finer ridges with it.
    vec2 fold=vec2(p.x-0.29*p.y,p.y);
    fold.x+=1.7*fbm(p*0.16,3);
    float ribs=ridgedFbm(fold*vec2(0.345,0.165)+3.6,8);
    float erosion=erodedFbm(p*0.31+vec2(2,7),6);
    float gully=3.15*(ribs-0.57)+1.72*erosion;
    float cliff=h+base+min(1.0,base*0.6)*gully;
    cliff+=0.20*smoothstep(0.4,2.4,base)*fbm(p*2.9+vec2(0.0,0.58*cliff),4);
    // A gentler debris apron fills the deepest cuts on the lower slopes.
    float fan=h+base*(0.67+0.10*faults.y)+0.08*fbm(p*3.0,3)*smoothstep(0.1,0.6,base);
    return max(cliff,fan);
}
vec2 map(vec3 p) {return vec2((p.y-alpineHeight(p.xz))*0.12,1.0);}

// Coarse-to-fine heightfield intersection. Distance-proportional sampling avoids the asymptotic
// slowdown of a small globally scaled gap near the horizon; crossings are refined by bisection.
vec3 traceAlpine(vec3 ro,vec3 rd) {
    float t=0.02,previous=0.0;
    for(int i=0;i<ALPINE_TRACE_STEPS;i++) {
        vec3 p=ro+rd*t;
        if (rd.y >= 0.0 && p.y > 21.5) break;
        if (alpineMayHit(p) && p.y < max(WATER,alpineHeight(p.xz))) {
            float lo=previous,hi=t;
            for(int j=0;j<10;j++) {
                float mid=0.5*(lo+hi);
                vec3 q=ro+rd*mid;
                if(q.y>max(WATER,alpineHeight(q.xz)))lo=mid;else hi=mid;
            }
            return vec3(0.5*(lo+hi),1.0,float(i));
        }
        previous=t;
        t+=0.027+0.013*t;
        if(t>FAR_DISTANCE)break;
    }
    return vec3(-1.0,0.0,float(ALPINE_TRACE_STEPS));
}


vec3 alpineSky(vec3 rd) {
    vec3 c=simpleSky(rd,ALPINE_SUN)*vec3(0.072,0.23,0.53);
    float glow=pow(max(dot(rd,ALPINE_SUN),0.0),5.0);
    c+=vec3(1.0,0.68,0.39)*(glow*3.5+2.85*exp(-8.8*max(rd.y,0.0)));
    vec2 q=rd.xz/max(rd.y+0.08,0.08)*vec2(1.38,3.45)-vec2(iTime*0.028,0);
    q+=vec2(0.44,0.85)*fbm(q*0.57,5);
    q.y+=0.22*fbm(q*1.8,4);
    float veil=fbm(q,7)+0.26*fbm(q*vec2(1.3,4.0),5);
    return mix(c,vec3(3.1,1.42,0.74),smoothstep(0.035,0.48,veil)*0.49);
}

// Traverse a rotated grid in front-to-back order. Keep each tree inside
// its cell so both the camera and sunlight can find the same crown.
const float SPACING=0.105;
vec4 trees(vec3 ro,vec3 rd,float limit) {
    if(ro.y>1.48 && rd.y>=0.0)return vec4(-1);
    float t=max(0.0,(ro.y-1.48)/max(0.000001,-rd.y));
    const mat2 turn=mat2(0.8,0.6,-0.6,0.8);
    vec2 origin=turn*ro.xz/SPACING;
    vec2 dir=turn*rd.xz/SPACING;
    vec2 cell=floor(origin+dir*t);
    vec2 delta=1.0/max(abs(dir),vec2(0.00001));
    vec2 next=(0.5+sign(dir)*(cell+0.5-origin))*delta;
    for(int i=0;i<326;i++){
        if(t>min(limit,24.0) || ro.y+rd.y*t>1.481)break;
        vec2 seed=hash22(cell);
        vec2 root=transpose(turn)*(cell+0.5+(seed-0.5)*0.32)*SPACING;
        vec2 axis=step(next.xy,next.yx);
        t=min(next.x,next.y);
        cell+=axis*sign(dir);
        next+=axis*delta;
        if(abs(root.x)>8.0)continue;
        float along=dot(root-ro.xz,rd.xz)/max(dot(rd.xz,rd.xz),1e-6);
        vec2 offset=ro.xz+along*rd.xz-root;
        float w=length(offset);
        if(w>0.035 || along>limit+0.02 || along<0.0 || channel(root)<-0.5)continue;
        float grove=fbm(root*0.75,3)+0.12*min(abs(root.x),3.0);
        if(grove<0.22*seed.x)continue;
        float base=alpineHeight(root);
        if(base<WATER+0.04 || base>1.16)continue;
        // Thin soils and high exposure stunt the crown. Exclude cliffs.
        vec2 slope=vec2(alpineHeight(root+vec2(0.04,0)),alpineHeight(root+vec2(0,0.04)))-base;
        float health=1.0-smoothstep(0.48,1.36,base+6.0*length(slope)-0.35*grove);
        if(health<0.14)continue;
        float age=hash12(root*1345.6);
        float size=(0.073+0.171*age)*sqrt(health)*(1.0-smoothstep(17.0,24.0,along));
        float y=(ro.y+along*rd.y-base)/max(size,0.001);
        if(y<0.0 || y>1.0)continue;
        float branch=fract(y*(4.0+7.0*seed.y)+seed.x+0.21*sin(y*29.0+seed.x*7.0));
        float tuft=gradientNoise(vec2(offset.x-offset.y,y*0.35)*63.0+seed*21.0);
        // Asymmetric branch lengths along the exposed edge.
        float spread=1.0+0.34*gradientNoise(vec2(y*6.0,age*31.0)+offset*23.0);
        float radius=spread*size*(0.13+0.13*seed.x)*pow(1.0-y,0.41+0.6*seed.y)*(1.05-0.44*branch+0.57*tuft)*smoothstep(0.025,0.11+0.29*seed.x,y);
        if(w<min(0.035,radius) || w<0.016*size*(1.0-y)) {
            float side=dot(offset,ALPINE_SUN.xz)/max(radius,0.001);
            return vec4(along,y,clamp(side,-1.0,1.0),branch+tuft);
        }
    }
    return vec4(-1);
}

// Integrate a drifting, shallow inversion layer along both optical paths.
// Sampling world positions makes the mist continue through the reflection.
vec3 valleyAir(vec3 col,vec3 ro,vec3 rd,float distanceToHit) {
    vec3 haze=vec3(0.26,0.41,0.67)+vec3(1.0,0.62,0.24)*pow(max(0.0,dot(rd,ALPINE_SUN)),4.0);
    float fog=heightFog(ro,rd,distanceToHit,0.007,0.43);
    float ds=min(distanceToHit,38.0)/12.0;
    float mist=0.0;
    for(int j=0;j<12;j++){
        vec3 q=ro+rd*(float(j)+0.5)*ds;
        if(q.y>3.5)break;
        vec2 wind=q.xz*0.20-vec2(iTime*0.029,0.0);
        float height=q.y-0.62-0.85*fbm(wind,4);
        float layer=exp(-3.4*height*height);
        float densityMask=fbm(wind+vec2(2.0,q.y*1.25),4);
        mist+=layer*smoothstep(-0.24,0.25,densityMask)*smoothstep(0.0,10.0,-q.z);
    }
    return mix(mix(col,haze,fog),vec3(0.49,0.52,0.64),1.0-exp(-0.063*mist*ds));
}

vec3 landscape(vec3 ro,vec3 rd,vec3 hit,vec4 fir) {
    if(hit.x<0.0 && fir.x<0.0)return alpineSky(rd);
    if(fir.x>0.0)hit.x=fir.x;
    vec3 p=ro+rd*hit.x;
    float footprint=hit.x*2.0/(iResolution.y*LENS);
    vec3 n=calcNormal(p,max(0.002,footprint*0.55));
    vec2 face=p.xz+p.y*vec2(0.51,0.74);
    float chips=fbmLod(face*14.0,5,footprint*10.0);
    // Follow the deformed beds through vertical exposures as well as ledges.
    float bedding=p.y+0.31*p.x+0.53*fbm(face*0.83,5);
    float fracture=fbmLod(face*3.4,5,footprint*2.3);
    float strata=fbmLod(vec2((p.x+p.z)*2.1,bedding*10.0),4,footprint*5.0);
    // Project jointing onto the upright face to avoid pulling horizontal
    // texture samples into long stripes on the near-vertical scarp.
    vec2 scarp=vec2(p.x+0.63*p.z,p.y+0.18*p.x);
    float joints=fbmLod(scarp*vec2(4.2,2.7)+fracture,5,footprint*2.8);
    float grain=chips+strata*0.52+fracture*0.68+joints*0.86*(1.0-n.y);
    vec3 broad=calcNormal(p,0.17);
    float toe=alpineHeight(p.xz+0.23*broad.xz)+alpineHeight(p.xz-0.23*broad.xz)-2.0*p.y;
    float talus=smoothstep(0.02,0.15,toe)*smoothstep(0.55,0.91,broad.y);
    float retention=mix(n.y,broad.y,0.48)+0.09*clamp(toe,-0.65,0.65);
    float snow=smoothstep(SNOW_ALTITUDE-0.2,SNOW_ALTITUDE+2.0,p.y+0.8*grain)*
        smoothstep(0.44,0.72,retention+grain*0.32+0.032*p.y);
    float grass=smoothstep(0.52,0.88,n.y+grain*0.3)*(1.0-smoothstep(1.1,2.6,p.y));
    grass*=1.0-talus;
    grass*=smoothstep(WATER,WATER+0.07,p.y+grain*0.08);
    vec3 rock=vec3(0.096,0.088,0.082)*exp(1.65*grain);
    vec3 meadow=mix(vec3(0.039,0.069,0.021),vec3(0.235,0.17,0.036),
        smoothstep(-0.25,0.45,fbm(p.xz*1.34,5)+0.65*grain));
    // Small meadow tussocks and a broken shingle band at the waterline.
    float grit=fbmLod(p.xz*51.0,3,footprint*27.0);
    meadow*=exp(1.35*grit+0.65*chips);
    rock*=exp(grit+talus*0.32)*mix(0.29,1.0,smoothstep(WATER,WATER+0.05,p.y));
    vec3 albedo=mix(mix(rock,meadow,grass),vec3(0.84,0.91,1.0),snow);
    float shadow=softShadow(p+n*0.025,ALPINE_SUN,0.023,18.0,18.0);
    if(fir.x>0.0) {
        grass=1.0;
        snow=0.0;
        n=normalize(vec3(-fir.z,0.45,0.45));
        albedo=vec3(0.018,0.046,0.024)*(0.15+fir.y)*(0.7+0.6*fir.w);
    } else if(p.y<1.1 && shadow>0.0) {
        if(trees(p+vec3(0,0.004,0),ALPINE_SUN,1.0).x>0.0)shadow*=0.035;
    }
    // The sun clears the western ridge first at the summit. A band of
    // broken cloud shades the basin while its shadow drifts across the shore.
    vec2 sunPlane=p.xz+ALPINE_SUN.xz*(16.0-p.y)/max(ALPINE_SUN.y,0.01);
    float gap=fbm(sunPlane*0.11-vec2(0.008*iTime,0.0),4);
    shadow*=mix(0.10,1.0,smoothstep(-0.07,0.23,gap+0.095*p.y));
    vec3 col=shadePBR(n,-rd,ALPINE_SUN,albedo,0.84,0.0)*vec3(6.7,2.65,1.17)*shadow;
    if(fir.x>0.0)col=albedo*vec3(4.5,2.7,0.85)*shadow*max(0.0,fir.z+0.4*fir.y);
    col+=albedo*hemisphereLight(n,vec3(0.075,0.152,0.31),vec3(0.055,0.046,0.053));
#if DEBUG_MODE == 1
    return vec3(p.y/16.0);
#elif DEBUG_MODE == 2
    return n*0.5+0.5;
#elif DEBUG_MODE == 3
    return vec3(grass,1.0-grass,0.0)*(1.0-snow)+vec3(0,0,snow);
#endif
    return valleyAir(col,ro,rd,hit.x);
}

vec3 alpineRender(vec2 coord) {
    vec2 uv=(2.0*coord-iResolution.xy)/iResolution.y;
    // The forward and lateral moves share a phase. The target stays ahead.
    float travel=0.25*iTime;
    vec3 ro=vec3(0.2+0.68*sin(travel*0.4),0.96,10.0-1.6*sin(travel/2.5));
    ro.y=max(ro.y,alpineHeight(ro.xz)+0.7);
    vec3 rd=cameraRay(cameraMatrix(ro,ro+vec3(-0.066,-0.012,-1.0),0.0),uv,LENS);
    vec3 hit=traceAlpine(ro,rd);
#if DEBUG_MODE == 4
    return debugHeat(hit.z/float(ALPINE_TRACE_STEPS));
#endif
    vec4 fir=trees(ro,rd,hit.x<0.0 ? FAR_DISTANCE : hit.x);
    vec3 p=ro+hit.x*rd;
#if DEBUG_MODE == 0
    if(fir.x<0.0 && hit.x>0.0 && p.y<WATER+0.0001) {
        float depth=max(WATER-alpineHeight(p.xz),0.0);
        vec2 q=p.xz-vec2(0,iTime*0.135);
        vec3 ripple=gradientNoiseD(q*vec2(4.0,17.0)+fbm(q*3.0,3));
        vec3 swell=gradientNoiseD(p.xz*vec2(1.6,4.2)-vec2(iTime*0.27,iTime*0.52));
        vec2 tilt=(ripple.yz*vec2(0.0014,0.003)+swell.yz*0.002)*smoothstep(0.0,0.12,depth);
        // Distant ripples occupy a fraction of a pixel at grazing angles.
        tilt*=1.0-0.81*smoothstep(4.0,14.0,hit.x);
        vec3 wn=normalize(vec3(tilt.x,1,tilt.y));
        vec3 r=reflect(rd,wn);
        p.y=WATER+0.003;
        // One reflected ray. Stop at the first solid surface.
        vec3 bounce=traceAlpine(p,r);
        vec4 reflectedFir=trees(p,r,bounce.x<0.0 ? FAR_DISTANCE : bounce.x);
        vec3 reflection=landscape(p,r,bounce,reflectedFir);
        // Unpolarized dielectric Fresnel for air to cold fresh water.
        const float eta=1.333;
        float ci=clamp(-dot(rd,wn),0.0,1.0);
        float ct=sqrt(1.0-(1.0-ci*ci)/(eta*eta));
        float rs=(ci-eta*ct)/(ci+eta*ct);
        float rp=(eta*ci-ct)/(eta*ci+ct);
        float f=0.5*(rs*rs+rp*rp);
        vec3 body=vec3(0.001,0.013,0.017)*smoothstep(0.0,0.12,depth);
        return valleyAir(mix(body,reflection,f),ro,rd,hit.x);
    }
#endif
    return landscape(ro,rd,hit,fir);
}

void mainImage(out vec4 fragColor,in vec2 fragCoord) {
#if DEBUG_MODE == 0
    // Fixed subpixel samples keep the canopy stable without frame history.
    vec3 col=vec3(0);
    for(int i=0;i<3;i++){
        vec2 offset=vec2(-0.31,-0.21);
        if(i==1)offset=vec2(0.02,0.36);
        if(i==2)offset=vec2(0.29,-0.15);
        col+=tonemapAgX(alpineRender(fragCoord+offset)*1.15);
    }
    col=linearToSrgb(col/3.0)+ditherTPDF(fragCoord,iFrame);
#else
    vec3 col=alpineRender(fragCoord);
#endif
    fragColor=vec4(col,1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
