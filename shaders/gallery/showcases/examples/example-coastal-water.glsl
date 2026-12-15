#version 300 es
// Coastal Water | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-coastal-water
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
// Coastal water: analytic finite-depth waves, refracted seabed, reflected land, exact interface Fresnel,
// RGB Beer-Lambert attenuation, scattered-light approximation, shore/crest foam, GGX glints and filtered ripples.
// Single-pass visual study, not fluid simulation: caustics are artistic; reflected waves/multiple scattering are omitted.
// @render time=5.0
// @variant QUALITY=1
// @variant QUALITY=3
// @variant DEBUG_MODE=1
// @variant DEBUG_MODE=2
// @variant DEBUG_MODE=3
// @variant DEBUG_MODE=4
// @variant DEBUG_MODE=5
// @variant DEBUG_MODE=6
#define QUALITY 2 // 1 interactive: sky reflection | 2 high: land reflection | 3 still: 4x AA, more waves/steps
#define DEBUG_MODE 0 // 0 beauty | 1 optical path | 2 normals | 3 foam | 4 primary steps | 5 Fresnel | 6 transmission

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
const float TAU = 6.28318530717959;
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
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}

// ---- shader-skills library: water ----
// Angular frequency sqrt(g*k*tanh(k*depth)) for finite-depth gravity waves. Nonpositive inputs are clamped.
float waterDispersion(float k, float depth, float gravity) {
    k = max(k,0.0);
    float e = exp(-2.0*k*max(depth,0.0));
    return sqrt(max(gravity,0.0)*k*(1.0-e)/(1.0+e));
}
// One sinusoidal wave: vec4(height, dh/dx, dh/dz, Laplacian). Direction is normalized internally; zero uses +X. wavelength > 0, amplitude in meters. footprint filters waves below 2-6 pixels; derivatives hold it constant.
vec4 waterWaveD(vec2 xz, float time, vec2 direction, float wavelength, float amplitude, float depth, float footprint) {
    float dl = length(direction);
    vec2 dir = dl>0.000001 ? direction/dl : vec2(1.0,0.0);
    float lengthM = max(wavelength,0.0001);
    float k = TAU/lengthM;
    float keep = smoothstep(2.0,6.0,lengthM/max(footprint,0.000001));
    float phase = k*dot(dir,xz)-waterDispersion(k,depth,9.81)*time;
    float h = amplitude*keep*sin(phase);
    return vec4(h, amplitude*keep*k*cos(phase)*dir, -k*k*h);
}
// Exact unpolarized dielectric Fresnel for a positive incident cosine and positive refractive indices. Returns 1 for total internal reflection. Caller chooses etaIncident/etaTransmitted for the ray's side.
float fresnelDielectric(float cosIncident, float etaIncident, float etaTransmitted) {
    float ci = clamp(abs(cosIncident),0.0,1.0);
    float ei = max(etaIncident,0.000001), et = max(etaTransmitted,0.000001);
    if (abs(ei-et)<0.0000001) return 0.0;
    float sinT2 = (ei*ei)/(et*et)*max(0.0,1.0-ci*ci);
    if (sinT2>=1.0) return 1.0;
    float ct = sqrt(max(0.0,1.0-sinT2));
    float rs = (ei*ci-et*ct)/max(ei*ci+et*ct,0.000001);
    float rp = (et*ci-ei*ct)/max(et*ci+ei*ct,0.000001);
    return clamp(0.5*(rs*rs+rp*rp),0.0,1.0);
}
// Beer-Lambert RGB transmittance exp(-extinction*pathLength). Negative extinction/path is clamped to zero. Use the refracted optical path, not vertical water depth. Attenuation alone does not add scattered light.
vec3 beerTransmittance(vec3 extinction, float pathLength) {
    return exp(-max(extinction,vec3(0.0))*max(pathLength,0.0));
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

// ---- shader-skills library: atmosphere ----
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}

// ---- shader-skills library: post ----
// Subpixel offset in [-0.5, 0.5)^2 for sample i of a supersampling loop (R2 low-discrepancy sequence). Better coverage than a regular grid for any sample count.
vec2 aaOffset(int i) {
    return fract(0.5 + float(i) * vec2(0.7548776662, 0.5698402910)) - 0.5;
}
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
const int WATER_AA=QUALITY==3?4:1;
const int WATER_WAVES=QUALITY==3?12:8;
const int WATER_STEPS=QUALITY==3?240:180;
const vec3 COAST_SUN=normalize(vec3(0.68,0.52,-0.705));
const vec3 EXTINCTION=vec3(0.42,0.085,0.045); // illustrative clear turquoise water, 1/m
const float WATER_IOR=1.333;
const float WATER_FAR=95.0;

const float FOCAL=2.04;

// Cut the spur with a sea cave oriented down the prevailing swell.
// Positive field values are outside. Keep the floor below the arch intact.
float coastField(vec3 p) {
    vec2 x=p.xz;
    float sand=-2.02+0.63*gradientNoise(x*0.35)-9.7*smoothstep(2.0,19.0,-x.y);
    if(x.y < -33.0 || abs(x.x)>31.0)return p.y-sand;
    vec2 q=x+0.37*vec2(gradientNoise(x*0.54),gradientNoise(x*0.79+14.0));
    // A resistant pale cap over recessive ochre beds. The same dipping
    // boundary controls both the cut into the wall and its mineral colour.
    float dip=p.y+0.24*p.x+0.11*p.z;
    float erode=gradientNoise(vec2(0.77*x.x-0.36*x.y,min(dip,2.4)*1.58));
    float hard=smoothstep(-0.17,0.08,dip+0.26*erode);
    float flute=gradientNoise(vec2(1.73*x.x+0.38*x.y,0.39*min(dip,2.4)));
    vec2 u=q+vec2(7.7,10.0);
    u.y+=0.51*u.x-0.36*hard-0.40*erode-0.50*flute;
    u.y-=1.12*exp(-0.91*(u.x+1.74)*(u.x+1.74));
    u.y+=0.72*exp(-1.5*(u.x+3.55)*(u.x+3.55));
    u.y+=0.24*exp(-5.0*abs(p.y-0.26));
    u.x+=0.32*erode-0.41*hard;
    float r=max(abs(u.y)*1.76,u.x);
    float spur=min(5.28-0.18*u.x-0.09*u.y*u.y, (5.95-r)*3.05);
    spur=min(spur,2.7*(u.x+9.0));
    float high=gradientNoise(q*0.44)*1.05+0.44*gradientNoise(q*1.17);
    spur+=high;
    vec2 b=q-vec2(11.8,-19.0);
    b.x+=0.43*b.y;
    float stack=min(4.3-0.79*abs(b.x+0.78)-0.47*b.y,3.0*(2.75-length(b*vec2(0.74,1.0))))+high;
    stack=max(stack,min(2.7-0.8*b.y,3.4*(1.08-length(b-vec2(2.6,0.48))))+high);
    float rock=max(spur,stack);
    rock=max(rock,min(1.33+0.4*high,2.0*(1.24-length(q-vec2(7.4,-17.2)))));
    // Wave-cut platforms and detached blocks dip toward the channel.
    vec2 v=q+vec2(5.3,4.7);
    float toe=min(0.43-0.10*v.x+0.48*high,1.95*(1.16-length(v*vec2(0.29,0.87))));
    float platform=min(0.64+0.12*x.x,1.7*(1.04-length((q-vec2(-3.7,3.9))*vec2(0.62,1.14))))+high*0.52;
    float shelf=min(0.31+0.47*high,2.25*(1.15-length((q-vec2(4.17,2.36))*vec2(0.53,1.0))));
    float talus=min(1.64+0.13*x.x+high,2.55*(1.48-length((q-vec2(-8.82,-3.83))*vec2(0.67,1.12))));
    rock=max(rock,max(max(talus,toe),max(platform,shelf)));
    // Weathering follows tilted beds, with steep joints along strike.
    float joint=gradientNoise(q*vec2(1.35,0.68));
    float relief=0.33*joint+0.134*gradientNoise(x*3.8)+0.049*gradientNoise(x*9.4);
    rock+=relief-0.29*exp(-14.0*abs(joint-0.08));
    float d=p.y-rock;
    float strata=gradientNoise(vec2(x.x+0.51*x.y,dip*4.25));
    d-=smoothstep(-0.5,1.2,p.y)*(1.0-smoothstep(3.2,4.2,p.y))*(0.41*strata+0.15*gradientNoise(p*5.4));
    if(x.x<0.0 && x.y< -2.0) {
        float across=x.x+5.54-0.29*(x.y+10.0)+0.13*p.y;
        float cave=2.02-length(vec2(across,(p.y-0.04)*0.66));
        cave+=0.21*high+0.13*gradientNoise(vec2(across,p.y)*2.4);
        d=max(d,3.0*min(cave,p.y+1.4));
    }
    // Broken shoal oblique to the incoming swell.
    float bar=abs(x.y+1.95-0.42*x.x+0.48*high);
    float shelfTop=-0.63-0.55*bar+0.21*joint+0.12*high-0.74*smoothstep(0.75,3.2,x.x);
    float reef=-1.85+0.71*high+0.49*joint+relief-9.5*smoothstep(1.5,12.0,-x.y);
    return min(d,p.y-max(max(sand,reef),shelfTop));
}

vec3 coastBedNormal(vec3 p,float eps) {
    vec2 e=vec2(eps,0.0);
    vec3 n=vec3(coastField(p+e.xyy)-coastField(p-e.xyy),
                coastField(p+e.yxy)-coastField(p-e.yxy),
                coastField(p+e.yyx)-coastField(p-e.yyx));
    return dot(n,n)>1e-12?normalize(n):vec3(0,1,0);
}

vec4 coastWaves(vec2 p,float footprint) {
    vec4 sum=vec4(0.0);
    // Bend the two longest wave trains. Chain rule keeps the slope
    // consistent with the displaced phase even at grazing incidence.
    vec3 bend=gradientNoiseD(p*0.26);
    vec2 axis=vec2(0.85,0.53);
    for(int i=0;i<WATER_WAVES;i++) {
        float fi=float(i);
        float angle=1.88+fi*2.39996;
        float wavelength=5.9*pow(0.634,fi);
        float amp=0.105*pow(0.526,fi);
        // Fixed reference depth in phase avoids spatially varying frequency drifting out of phase along the shore.
        float warp=i<2?0.92:0.0;
        vec4 wave=waterWaveD(p+warp*axis*bend.x+vec2(fi*1.37,fi*0.79+0.84),iTime,vec2(cos(angle),sin(angle)),wavelength,amp,3.0,footprint);
        wave.yz+=warp*0.26*bend.yz*dot(wave.yz,axis);
        // Second harmonic sharpens the arriving crest. Use the filtered
        // height so distant slopes relax together with their displacement.
        if(i==0){
            float h=wave.x;
            wave.w=(1.0+4.6*h)*wave.w+4.6*dot(wave.yz,wave.yz);
            wave.yz*=1.0+4.6*h;
            float filteredAmp=amp*smoothstep(2.0,6.0,wavelength/max(footprint,1e-6));
            wave.x+=2.3*(h*h-0.5*filteredAmp*filteredAmp);
        }
        sum+=wave;
    }
    // Short wind ripples decorrelate the regular wave fronts. Include the
    // gradient of the displacement and leave the crest cue to the swell.
    float keep=1.0-smoothstep(0.03,0.126,footprint);
    vec3 ripple=simplexNoiseD(p*3.9-vec2(0.52,0.94)*iTime,1.8*iTime);
    sum.xyz+=0.00355*keep*ripple*vec3(1.0,3.9,3.9);
    return sum;
}

vec2 traceCoast(vec3 ro,vec3 rd,bool includeWater,int maxSteps) {
    float t=0.01,previous=0.0,steps=0.0;
    float closing=abs(rd.y)+5.4*length(rd.xz);
    for(int i=0;i<WATER_STEPS;i++) {
        if(i>=maxSteps)break;
        steps=float(i+1);
        vec3 p=ro+rd*t;
        float gap=coastField(p)/closing;
        if(includeWater) {
            float water=p.y-0.25;
            if(p.y<0.28) {
                float fp=2.0*t/(iResolution.y*FOCAL*max(abs(rd.y),0.1));
                water=p.y-coastWaves(p.xz,fp).x;
            }
            gap=min(gap,water/(abs(rd.y)+0.89));
        }
        if(gap<0.0) {
            float lo=previous,hi=t;
            for(int j=0;j<10;j++) {
                float mid=0.5*(lo+hi);
                vec3 q=ro+rd*mid;
                float d=coastField(q);
                if(includeWater && q.y<0.28) {
                    float fp=2.0*mid/(iResolution.y*FOCAL*max(abs(rd.y),0.1));
                    d=min(d,q.y-coastWaves(q.xz,fp).x);
                }
                if(d>0.0)lo=mid;else hi=mid;
            }
            return vec2(0.5*(lo+hi),steps);
        }
        previous=t;
        t+=max(gap,0.012+0.0019*t);
        if(p.y>7.0 && rd.y>=0.0)break;
        if(t>WATER_FAR)break;
    }
    if(includeWater && rd.y < -0.0001) return vec2(max(0.01,-ro.y/rd.y),steps);
    return vec2(-1.0,steps);
}

// Distant headlands live in the environment, shared by direct and reflected rays.
vec3 coastSky(vec3 rd) {
    float y=max(rd.y,0.0);
    float mu=clamp(dot(rd,COAST_SUN),0.0,1.0);
    float glow=pow(mu,8.0);
    vec3 haze=mix(vec3(1.05,1.21,1.4),vec3(2.38,1.26,0.56),glow);
    vec3 c=mix(haze,vec3(0.038,0.162,0.375),1.0-exp(-5.8*y));
    vec2 uv=rd.xz/(y+0.095)*vec2(0.71,1.24)+vec2(0.009*iTime,0.0);
    float mass=fbm(uv*0.66,6)+0.22*fbm(uv*4.5,4);
    float cloud=smoothstep(-0.08,0.28,mass);
    vec3 cloudLight=mix(vec3(2.2,1.69,1.25),vec3(0.44,0.46,0.54),smoothstep(0.04,0.59,mass));
    c=mix(c,cloudLight,cloud*0.69);
    c+=vec3(2.95,1.58,0.78)*(glow+3.0*pow(mu,220.0));
    for(int i=0;i<3;i++){
        float f=float(i);
        float x=rd.x*4.5+f*13.3;
        float ridge=0.114+0.16*fbm(vec2(x,3.1),6)-f*0.058-0.123*exp(-10.0*(rd.x-0.23)*(rd.x-0.23));
        vec3 mountain=mix(vec3(0.085,0.135,0.19),haze,clamp(0.59-0.23*f+0.31*glow-1.2*y,0.0,1.0));
        c=mix(c,mountain,1.0-smoothstep(ridge-0.0015,ridge+0.0015,y));
    }
    return c;
}

// Increasing intervals resolve contact first. Penumbra expands with blocker distance.
float coastLight(vec3 p,vec3 l) {
    float vis=1.0,t=0.055;
    for(int i=0;i<29;i++){
        vec3 q=p+t*l;
        float gap=coastField(q);
        vis=min(vis,clamp(9.0*(gap+0.04)/t,0.0,1.0));
        if(vis<=0.0 || q.y>7.0)break;
        t+=max(0.04+0.138*t,0.19*gap);
    }
    return vis;
}

vec3 shadeCoastBed(vec3 p,vec3 n,bool submerged,float footprint,vec3 view) {
    float dip=p.y+0.24*p.x+0.11*p.z;
    vec2 uv=vec2(p.x-0.52*p.z,dip);
    float pore=fbmLod(uv*6.7,5,footprint*3.4);
    float strata=fbmLod(uv*vec2(0.42,3.5)+0.11*pore,5,footprint*2.9);
    float runoff=fbmLod(uv*vec2(2.3,0.25),4,footprint*1.7);
    float grain=gradientNoise(p*33.0)*(1.0-smoothstep(0.012,0.042,footprint));
    float cap=smoothstep(-0.19,0.10,dip+0.26*gradientNoise(vec2(0.77*p.x-0.36*p.z,dip*1.58))+0.16*pore);
    vec3 stone=mix(vec3(0.29,0.155,0.08),vec3(0.64,0.49,0.33),cap);
    float stain=smoothstep(-0.16,0.33,runoff+0.41*pore+0.14*grain);
    stone*=mix(vec3(0.63,0.60,0.55),vec3(1.2,1.22,1.25),stain);
    stone*=clamp(0.96+strata*0.62+pore*0.48+runoff*0.42+grain*0.35,0.21,1.62);
    float tide=p.y+0.18*pore+0.08*runoff;
    float damp=1.0-smoothstep(0.24,0.55,tide);
    vec3 algae=mix(vec3(0.024,0.021,0.013),vec3(0.063,0.068,0.025),
                   smoothstep(-0.11,0.31,pore+grain*0.4+0.2*n.y));
    stone=mix(stone,algae,damp);
    vec4 colony=voronoi(uv*36.0,0.95);
    float ring=1.0-smoothstep(0.038,0.23,abs(colony.x-0.24));
    float shells=ring*smoothstep(-0.09,0.41,grain+0.62*pore)*(1.0-smoothstep(0.048,0.22,abs(tide-0.29)));
    stone+=vec3(0.32,0.28,0.21)*shells;
    vec4 flake=gradientNoiseD(p*vec3(10.0,22.0,10.0));
    vec3 slope=flake.yzw-n*dot(n,flake.yzw);
    n=normalize(n+0.23*slope*(1.0-smoothstep(0.018,0.065,footprint)));
    float plants=smoothstep(2.25,3.6,p.y)*smoothstep(0.52,0.82,n.y+pore*0.61)
                *smoothstep(-0.26,0.0,runoff+pore);
    vec3 albedo=mix(stone,vec3(0.064,0.091,0.016)*max(0.3,1.0+pore*2.0),plants);
    vec3 light=COAST_SUN;
    float focus=1.0;
    if(submerged){
        float sand=smoothstep(0.41,0.82,n.y)*smoothstep(0.42,1.36,-p.y+grain*0.28);
        albedo=mix(albedo,vec3(0.63,0.55,0.37)*(0.86+0.35*grain),sand);
        light=-refract(-COAST_SUN,vec3(0,1,0),1.0/WATER_IOR);
        vec2 u=p.xz-light.xz*p.y/light.y;
        vec2 warp=vec2(simplexNoiseD(u*1.3,iTime).x,simplexNoiseD(u*1.6+9.0,-iTime).x);
        vec4 cells=voronoi(u*1.95+0.48*warp+0.15*iTime,0.93);
        float edge=cells.y-cells.x;
        focus+= (2.25*exp(-13.0*edge)-0.39)*(1.0-smoothstep(0.018,0.105,footprint));
    }
    float vis=coastLight(p+0.036*n,light);
    vec3 direct=vec3(4.05,3.14,2.05)*max(dot(n,light),0.0)*vis*focus;
    vec3 ambient=hemisphereLight(n,vec3(0.31,0.40,0.57),vec3(0.028,0.065,0.093));
    float cavity=0.0;
    for(int i=0;i<4;i++){
        float a=float(i)*1.570796+0.4;
        cavity+=clamp((-coastField(p+0.42*vec3(cos(a),0.0,sin(a))))/0.42,0.0,1.0);
    }
    vec3 color=albedo*(direct+ambient)*(1.0-0.21*cavity);
    if(!submerged) {
        // Damp rock catches a broad sky reflection with sharp raking facets.
        vec3 mirrorDir=reflect(-view,n);
        float film=damp*(0.66+0.34*exp(-abs(tide)*4.6));
        float f=fresnelDielectric(max(0.0,dot(view,n)),1.0,WATER_IOR);
        color+=film*(vec3(0.22,0.33,0.43)*f*smoothstep(-0.1,0.57,mirrorDir.y)
                    +vis*vec3(2.72,2.04,1.33)*specularGGX(n,view,COAST_SUN,0.32,vec3(0.023)));
    }
    if(submerged)color*=beerTransmittance(EXTINCTION,max(-p.y,0.0)/light.y);
    return color;
}

vec3 renderCoast(vec2 coord) {
    vec2 uv=(2.0*coord-iResolution.xy)/iResolution.y;
    vec3 ro=vec3(0.3,2.91,8.3);
    vec3 rd=cameraRay(cameraMatrix(ro,vec3(-0.58,0.23,-7.5),0.0),uv,FOCAL);
    // Direct disk only. GGX accounts for the sun on water.
    vec3 sky=coastSky(rd)+vec3(95.0,62.0,29.0)*sunDisk(rd,COAST_SUN,0.012,0.002);
    vec2 hit=traceCoast(ro,rd,true,WATER_STEPS);
#if DEBUG_MODE == 4
    return debugHeat(hit.y/float(WATER_STEPS));
#endif
#if DEBUG_MODE != 0
    if(hit.x<0.0)return vec3(0.0);
#else
    if(hit.x<0.0)return sky;
#endif
    vec3 p=ro+rd*hit.x;
    float footprint=2.0*hit.x/(iResolution.y*FOCAL);
    float bed=p.y-coastField(p);
    vec3 col;
    vec4 waves=coastWaves(p.xz,footprint/max(abs(rd.y),0.1));
    if(p.y-waves.x>=coastField(p)) {
#if DEBUG_MODE != 0
        return vec3(0.0);
#endif
        vec3 n=coastBedNormal(p,max(footprint,0.003));
        col=shadeCoastBed(p,n,false,footprint,-rd);
    } else {
        vec3 n=normalize(vec3(-waves.y,1.0,-waves.z));
        vec3 v=-rd;
        float F=fresnelDielectric(max(dot(n,v),0.0),1.0,WATER_IOR);
        // Integrate toward a rough, unresolved horizon as the footprint grows.
        float distant=smoothstep(14.0,48.0,hit.x);
        vec3 refracted=refract(rd,n,1.0/WATER_IOR);
        vec2 bottomHit=traceCoast(p-n*0.006,refracted,false,WATER_STEPS);
        float path=bottomHit.x>0.0?bottomHit.x:30.0;
        vec3 bottomPoint=p-n*0.006+refracted*path;
        float blur=footprint*(1.0+0.50*min(3.0,path));
        vec3 bottomColor=shadeCoastBed(bottomPoint,coastBedNormal(bottomPoint,max(0.016,blur)),true,blur,-refracted);
        vec3 T=beerTransmittance(EXTINCTION,path);
        vec3 body=bottomColor*T+vec3(0.004,0.054,0.089)*(1.0-T); // approximate in-scattered body light
        vec3 reflected=reflect(rd,n);
        vec3 reflection=coastSky(normalize(vec3(reflected.x,max(reflected.y,0.01),reflected.z)));
#if QUALITY >= 2
        vec2 reflectedHit=traceCoast(p+n*0.015,reflected,false,WATER_STEPS);
        if(reflectedHit.x>0.0) {
            vec3 rp=p+n*0.015+reflected*reflectedHit.x;
            float above=rp.y-coastWaves(rp.xz,footprint+0.012*reflectedHit.x).x;
            if(above>0.0) {
                float blurLand=footprint+0.006*reflectedHit.x;
                vec3 land=shadeCoastBed(rp,coastBedNormal(rp,max(0.014,blurLand)),false,blurLand,-reflected);
                reflection=mix(reflection,land,smoothstep(0.0,0.09+blurLand,above));
            }
        }
#endif
        float unresolved=smoothstep(0.02,0.18,footprint/max(abs(rd.y),0.1));
        reflection=mix(reflection,vec3(0.21,0.38,0.58),0.28*unresolved);
        float rough=mix(0.128,0.174,unresolved);
        vec3 glint=specularGGX(n,v,COAST_SUN,rough,vec3(0.02037))*vec3(1.29,0.94,0.61);
        float lit=coastLight(p+vec3(0,0.025,0),COAST_SUN);
        reflection=mix(reflection,vec3(0.16,0.32,0.46),0.81*distant);
        glint*=lit;
        // Swell drives the surge. Short ripples only modulate the surface
        // normal, so their rapid curvature cannot advect the entire foam field.
        vec2 axis=vec2(cos(1.88),sin(1.88));
        vec2 front=p.xz+vec2(0.0,0.84)+0.92*vec2(0.85,0.53)*gradientNoise(p.xz*0.26);
        vec4 swell=waterWaveD(front,iTime,axis,5.9,0.105,3.0,footprint);
        float surge=smoothstep(-0.093,0.084,swell.x+dot(axis,swell.yz)*0.37);
        float shore=0.0;
        for(int j=0;j<8;j++){
            float a=float(j)*0.785398;
            vec3 q=p+vec3(cos(a),0.0,sin(a))*(0.49+0.26*surge);
            shore+=smoothstep(-0.38,0.42,-coastField(q));
        }
        float shallow=smoothstep(-1.14,-0.09,bed);
        float wash=clamp(0.215*shore+shallow*0.39,0.0,1.0);
        vec2 drift=p.xz+1.46*swell.yz-0.085*iTime*axis;
        vec2 curl=vec2(simplexNoiseD(drift*1.7,iTime*0.7).x,simplexNoiseD(drift*1.8+17.0,-iTime*0.66).x);
        drift+=0.15*curl;
        float bubbles=fbmLod(drift*6.1,4,footprint*3.5);
        vec4 cell=voronoi(drift*6.8,0.94);
        float lace=exp(-9.0*(cell.y-cell.x));
        float resolved=1.0-smoothstep(0.012,0.036,footprint);
        float fizz=gradientNoise((p.xz+0.035*curl+0.6*swell.yz)*32.0-iTime*axis)*resolved;
        lace=mix(0.19,lace,1.0-smoothstep(0.025,0.092,footprint));
        float pulse=wash*(0.25+0.25*surge)+0.10*shallow*surge;
        // White streak on the spilling crest as it crosses the shoal.
        float breaker=smoothstep(-1.85,-0.69,bed)*smoothstep(0.005,0.094,swell.x)
                     *smoothstep(-0.046,0.052,-dot(axis,swell.yz)+0.06*bubbles);
        pulse+=breaker*(1.09+0.64*bubbles+0.28*curl.x)*(1.0-shallow*0.91);
        float foam=smoothstep(0.29,1.04,pulse+wash*(1.08*bubbles+0.54*lace+0.78*fizz));
        foam+=0.25*(1.0-smoothstep(0.01,0.13,p.y-bed));
        foam+=0.42*smoothstep(1.5,4.0,-waves.w)*shallow*surge*(1.0-unresolved);
        foam=clamp(foam,0.0,1.0)*(0.74+0.22*lace);
        float froth=clamp(0.82+0.38*bubbles+0.14*lace+0.58*fizz,0.45,1.16);
        col=mix(body*(1.0-F)+reflection*F+glint,froth*(vec3(0.37,0.45,0.53)+lit*vec3(1.72,1.48,1.26)),foam);
#if DEBUG_MODE == 1
        return vec3(path/12.0);
#elif DEBUG_MODE == 2
        return n*0.5+0.5;
#elif DEBUG_MODE == 3
        return vec3(foam);
#elif DEBUG_MODE == 5
        return vec3(F);
#elif DEBUG_MODE == 6
        return T;
#endif
    }
    return mix(col,vec3(0.44,0.55,0.67),1.0-exp(-hit.x*0.0025-0.52*smoothstep(18.0,86.0,hit.x)));
}

void mainImage(out vec4 fragColor,in vec2 fragCoord) {
    vec3 col=vec3(0.0);
    for(int i=0;i<WATER_AA;i++) {
        vec3 c=renderCoast(fragCoord+(WATER_AA>1?aaOffset(i):vec2(0.0)));
#if DEBUG_MODE == 0
        c=tonemapAgX(c*0.79);
        c=max(vec3(0.0),mix(vec3(dot(c,vec3(0.2126,0.7152,0.0722))),c,1.17));
#endif
        col+=c/float(WATER_AA);
    }
#if DEBUG_MODE == 0
    col=linearToSrgb(col)+ditherTPDF(fragCoord,iFrame);
#endif
    fragColor=vec4(col,1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
