#version 300 es
// Raymarch Sdf | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-raymarch-sdf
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
// Studio still life: a smooth-blended sculpture on a plinth, with a gold ring.
// Shows: SDF modeling (smooth union whose blend weight also blends color), PBR key light with soft shadows,
// sky fill + bounce with AO, sky reflections, ray-footprint filtering, fog, AgX, supersampling, DEBUG_MODE.
// Paste-ready version: python3 scripts/glsl_tools.py bundle after.glsl -o scene.glsl
// @render time=1.2

#define DEBUG_MODE 0   // 0 final | 1 distance slice | 2 normals | 3 material ids | 4 steps | 5 shadow/AO/blend | 6 light terms
#define AA 8           // samples per pixel (4-8 for stills)

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
const float PI  = 3.14159265358979;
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

// ---- shader-skills library: pattern ----
// Triangle wave, the integral of a square wave. Building block for box-filtered patterns.
vec2 triangleWave(vec2 x) { return 1.0 - 2.0 * abs(fract(x * 0.5) - 0.5); }
// Box-filtered checkerboard with unit squares: 0 or 1 up close, fading to 0.5 where squares are smaller than a pixel. Compute the footprint before any branching: w = fwidth(p) (or max(abs(dFdx(p)), abs(dFdy(p)))).
float filteredChecker(vec2 p, vec2 w) {
    w = max(w, 1e-4);
    vec2 i = (triangleWave(p + 0.5 * w) - triangleWave(p - 0.5 * w)) / w;
    return 0.5 - 0.5 * i.x * i.y;
}

// ---- shader-skills library: sdf3d ----
// Sphere of radius r.
float sdSphere(vec3 p, float r) { return length(p) - r; }
// Torus in the XZ plane. t.x = major radius, t.y = tube radius.
float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}
// Capsule: segment a-b swept by radius r.
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}
// Vertical capped cylinder from y = -h to y = +h, radius r.
float sdCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}
// Capped cone (frustum) from y = -h (radius r1) to y = +h (radius r2). Set r2 = 0 for a pointed cone. Exact everywhere, including the base cap. Points below the base are outside.
float sdCappedCone(vec3 p, float h, float r1, float r2) {
    vec2 q = vec2(length(p.xz), p.y);
    vec2 top = vec2(r2, h);
    vec2 side = vec2(r2 - r1, 2.0 * h);
    vec2 toCap = vec2(q.x - min(q.x, (q.y < 0.0) ? r1 : r2), abs(q.y) - h);
    vec2 toSide = q - top + side * clamp(dot(top - q, side) / dot2(side), 0.0, 1.0);
    float s = (toSide.x < 0.0 && toCap.y < 0.0) ? -1.0 : 1.0;
    return s * sqrt(min(dot2(toCap), dot2(toSide)));
}
// Round cone: sphere r1 at y = 0 smoothly hulled with sphere r2 at y = h.
float sdRoundCone(vec3 p, float r1, float r2, float h) {
    float b = (r1 - r2) / h;
    float a = sqrt(1.0 - b * b);
    vec2 q = vec2(length(p.xz), p.y);
    float k = dot(q, vec2(-b, a));
    if (k < 0.0) return length(q) - r1;
    if (k > a * h) return length(q - vec2(0.0, h)) - r2;
    return dot(q, vec2(a, b)) - r1;
}
// Ellipsoid with semi-axes r. A fast approximation: the zero set is exact and the field is a bound outside for aspect ratios up to about 2:1. Inside, and for more stretched ellipsoids, the gradient exceeds 1 (measured: 2.5 at 4:1). March with stepScale 0.7-0.8 there, or build long shapes from sdCapsule / sdRoundCone instead.
float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    if (k1 < 1e-8) return -min(r.x, min(r.y, r.z));
    return k0 * (k0 - 1.0) / k1;
}

// ---- shader-skills library: sdf2d ----
// Unsigned distance to segment a-b. Subtract a width to get a stroke.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
// Smooth intersection, the mirror of smin.
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Smooth subtraction: a with b carved out, with filleted edges.
float smoothSubtract(float a, float b, float k) { return smax(a, -b, k); }
// Smooth union that also returns the blend weight. Returns vec2(distance, weight), where weight is 1 when the result is fully a and 0 when fully b. Use the weight to mix material colors across the blend.
vec2 sminBlend(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return vec2(mix(b, a, h) - k * h * (1.0 - h), h);
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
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
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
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
// Split-sum environment specular without a lookup texture (Karis 2014, after Lazarov). Multiply by the sky or environment color in the reflection direction.
vec3 envBRDFApprox(vec3 f0, float NoV, float roughness) {
    vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
    float a = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    vec2 ab = vec2(-1.04, 1.04) * a + r.zw;
    return f0 * ab.x + ab.y;
}
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}

// ---- shader-skills library: color ----
// Exact sRGB decode (EOTF): encoded [0,1] -> linear.
vec3 srgbToLinear(vec3 c) {
    c = max(c, 0.0);
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// Relative luminance of linear Rec.709 / sRGB color.
float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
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
// Distance fog amount (0 = clear, 1 = fully fogged) for distance t.
float distanceFog(float t, float density) { return 1.0 - exp(-t * density); }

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
// Distance field as contour bands: warm outside, cool inside, white zero line. Bands are 0.1 units apart.
vec3 debugDistance(float d) {
    vec3 col = (d > 0.0) ? vec3(0.9, 0.6, 0.3) : vec3(0.4, 0.7, 0.85);
    col *= 1.0 - exp(-4.0 * abs(d));
    col *= 0.8 + 0.2 * cos(TAU * d / 0.1);
    return mix(col, vec3(1.0), 1.0 - smoothstep(0.0, 0.01, abs(d)));
}
// Normal as RGB.
vec3 debugNormal(vec3 n) { return 0.5 + 0.5 * n; }
// Distinct color per integer id.
vec3 debugIdColor(float id) {
    return 0.55 + 0.45 * cos(TAU * (0.618034 * id + vec3(0.0, 0.33, 0.67)));
}
// Heat ramp for a value in [0,1]: black, blue, magenta, orange, yellow, white.
vec3 debugHeat(float t) {
    t = clamp(t, 0.0, 1.0);
    return clamp(vec3(1.5 * t, 1.6 * t * t * t - 0.1, 0.9 * sin(PI * t) + 0.2 * t * t), 0.0, 1.0);
}

// ---- shader ----
// Beckoning • a porcelain automaton
const vec3 SUN_DIR = normalize(vec3(-.73,.89,.82));
const vec3 SUN_COLOR = vec3(2.19,1.69,1.24);
const vec3 SKY_FILL = vec3(.146,.173,.234);
const vec3 GROUND_FILL = vec3(0.16, 0.075, 0.039);
const float BLEND = 0.17;   // positive width of the neck blend
const float EXPOSURE = 1.12;
const float FOCAL = 4.228;  // focal length in half-frame heights
const float MAT_FLOOR = 1.0, MAT_PLINTH = 2.0, MAT_GLAZE = 3.0, MAT_GOLD = 4.0;
const float COLLAR=5., ARM=6., SLEEVE=7., PAWS=8., LINING=9., PETAL=10.;
const vec3 HINGE=vec3(.677,1.046,.513);

// A cam raises the paw slowly, then lets it curl over. The bell and
// its striker follow at different phases, in the frame of the hanger.
float phase(){return 3.03*iTime+2.52;}
vec3 pendant(vec3 p){
    p-=vec3(0,1.054,.567);
    float a=phase()-.71;
    p.xy=rot2(.087*sin(a)+.018*sin(2.*a))*p.xy;
    p.yz=rot2(.477+.054*cos(a))*p.yz;
    return p+vec3(0,.19,0);
}
const vec3 ivory = vec3(0.91,0.805,0.63);
const vec3 gilt = vec3(1.0,0.56,0.16);
const vec3 ink = vec3(0.009,0.006,0.009);
const vec3 red = vec3(.61,.022,.008);

// Inverse hinge transform. Keep decoration in the same space as the moving clay.
vec3 armSpace(vec3 p) {
    p-=HINGE;
    p.xy=rot2(.099)*p.xy;
    float t=phase();
    float lift=.473+.411*sin(t-.31*sin(t))-.049*cos(2.*t);
    p.yz=rot2(-lift)*p.yz;
    return p;
}

// Softly blend three digital pads into a palm instead of engraving cuts.
// Local +Y points at the toes and +Z faces the viewer.
float pawForm(vec3 u){
    float palm=sdEllipsoid(u,vec3(.186,.167,.157));
    vec3 digit=vec3(abs(u.x)-.115,u.y-.086,u.z-.070);
    float side=sdEllipsoid(digit,vec3(.084,.110,.095));
    float middle=sdEllipsoid(u-vec3(0,.104,.083),vec3(.091,.114,.096));
    return smin(palm,smin(side,middle,.039),.063);
}

vec3 sleeveSpace(vec3 p){
    if(p.x>0.){
        p-=HINGE;
        p.xy=rot2(.099)*p.xy;
    }else{
        p-=vec3(-.406,.604,.424);
        p.yz=rot2(-2.64)*p.yz;
    }
    return p;
}
vec3 earSpace(vec3 p){
    p.x = abs(p.x);
    p -= vec3(.38,1.765,0);
    p.xy = rot2(.265)*p.xy;
    return p;
}

// Turn the foot and lid from three bevelled blanks.
float blank(vec3 p,float y,float h,float r,float bevel){
    p.y-=y;
    p.z*=1.24;
    return (sdCylinder(p,h-bevel,r-bevel)-bevel)/1.24;
}

// Cupped, notched plum petals on the counter, with a central vein.
float fallen(vec3 p,vec2 center,float angle,float scale){
    vec2 q=rot2(angle)*(p.xz-center)/scale;
    float rise=min(.026,1.34*q.x*q.x+1.31*q.y*q.y+.078*abs(q.y));
    float rim=length(vec2(.614*q.x,q.y))-.057-.153*q.x;
    rim=max(rim,.021-length(q-vec2(.133,0)));
    return scale*max(rim,(abs(p.y/scale-.005-rise)-.005)*.81);
}
vec2 map(vec3 p) {
    vec2 res=vec2(p.y,MAT_FLOOR);
    {
        float petal=fallen(p,vec2(-1.33,-.204),-.51,1.02);
        petal=min(petal,fallen(p,vec2(-1.115,.045),.61,.81));
        petal=min(petal,fallen(p,vec2(-1.40,.183),1.21,.926));
        petal=min(petal,fallen(p,vec2(1.37,.26),-.341,1.14));
        petal=min(petal,fallen(p,vec2(1.091,.679),.24,.938));
        if(petal<res.x) res=vec2(petal,PETAL);
    }
    float base=min(blank(p,.04,.04,.941,.017),blank(p,.151,.056,1.012,.025));
    if(base<res.x) res=vec2(base,MAT_PLINTH);
    float gold=blank(p,.086,.023,.924,.01);

    // Cast bell. Revolve a tapered wall, hollow it from below and roll
    // its lip. Both the moving striker and hanging ring cast shadows.
    vec3 b=pendant(p);
    float wall=sdCappedCone(b,.079,.133,.085)-.009;
    wall=smin(wall,sdSphere(b-vec3(0,.049,0),.092),.028);
    float throat=sdCappedCone(b+vec3(0,.031,0),.109,.14,.071);
    wall=smoothSubtract(wall,throat,.005);
    // Repousse ridges follow the chased ivy band on the tapered wall.
    if(abs(b.y)<.057 && length(b.xz)>.084){
        float scallop=.012*sin(12.*atan(b.z,b.x));
        float chasing=min(abs(b.y-scallop),abs(abs(b.y)-.032));
        wall-=.0026*(1.-smoothstep(.0,.007,chasing));
    }
    wall=min(wall,sdTorus(b+vec3(0,.077,0),vec2(.139,.013)));
    wall=min(wall,sdTorus(b-vec3(0,.057,0),vec2(.101,.006)));
    vec3 striker=b-vec3(0,.074,0);
    striker.xy=rot2(.184*sin(phase()-1.46))*striker.xy;
    striker.yz=rot2(.12*cos(phase()))*striker.yz;
    float clapper=sdCapsule(striker,vec3(0),vec3(0,-.202,0),.009);
    clapper=min(clapper,sdSphere(striker+vec3(0,.202,0),.035));
    float ring=sdTorus((b-vec3(0,.165,0)).xzy,vec2(.049,.012));
    float bail=sdTorus((p-vec3(0,1.056,.532)).yxz,vec2(.043,.014));
    gold=min(gold,min(wall,min(ring,bail)));
    if(gold<res.x) res=vec2(gold,MAT_GOLD);
    if(clapper<res.x) res=vec2(clapper,LINING);

    // Head and haunches share the original two-glaze blend. The upper
    // chest narrows towards the neck beneath the separate rolled collar.
    vec3 q=vec3(abs(p.x),p.yz);
    float body=sdEllipsoid(p-vec3(0,.625,0),vec3(.576,.587,.48));
    body=smin(body,sdEllipsoid(q-vec3(.365,.433,.016),vec3(.31,.312,.357)),.1);
    body=smoothSubtract(body,p.y-.184,.024);
    vec3 foot=q-vec3(.338,.291,.434);
    foot.xz=rot2(.153)*foot.xz;
    foot.yz=rot2(-1.25)*foot.yz;
    float pads=pawForm(foot*vec3(.941,1.,1.24))*.80;
    pads=max(pads,.202-p.y);
    vec3 down=sleeveSpace(vec3(-abs(p.x),p.y,p.z));
    down.z=-down.z;
    float rest=pawForm((down-vec3(0,.022,0))*1.116)*.896;
    pads=min(pads,max(rest,p.x));
    if(pads<res.x) res=vec2(pads,PAWS);
    float head=sdEllipsoid(p-vec3(0,1.51,0),vec3(.679,.516,.52));
    vec3 e=earSpace(p);
    e.z*=1.42;
    float ear=sdRoundCone(e,.234,.052,.37)/1.42;
    float bowl=sdRoundCone(e-vec3(0,.104,.189),.137,.043,.211)/1.42;
    head=smin(head,smoothSubtract(ear,bowl,.033),.057);
    float muzzle=sdEllipsoid(p-vec3(0,1.409,.383),vec3(.22,.158,.135));
    head=smin(head,muzzle,.077);
    vec2 blob=sminBlend(head,body,BLEND);
    vec3 neck=p-vec3(0,1.099,0);
    neck.y+=.054*neck.z+.035*neck.z*neck.z;
    neck.x*=.915;
    float band=sdTorus(neck,vec2(.451,.075));
    band=min(band,sdTorus(vec3(neck.x,abs(neck.y)-.052,neck.z),vec2(.504,.011)));
    blob.x=smoothSubtract(blob.x,band-.001,.025);
    if(blob.x<res.x) res=vec2(blob.x,MAT_GLAZE+.99*blob.y);
    if(band<res.x) res=vec2(band,COLLAR);

    // Each sleeve is gathered under its cuff. The broader hanging fold
    // joins the shoulder, concealing the forepaw's spherical bearing.
    vec3 v=sleeveSpace(p);
    bool up=p.x>0.;
    float reach=up ? .318 : .209;
    vec3 gather=v;
    float fold=sin(28.*v.y+7.*v.x+3.*v.z);
    gather.z+=.014*fold+.009*sin(19.*v.x+4.*v.y);
    gather.x+=.012*sin(26.*v.y+9.*v.z);
    float tube=sdRoundCone(vec3(gather.x,-gather.y-.109,gather.z),.193,.216,reach-.094);
    tube=max(tube,v.y+.073);
    float shoulder=sdCapsule(p,up?vec3(.329,.819,.191):vec3(-.315,.791,.122),
                              up?vec3(.538,.712,.391):vec3(-.453,.782,.282),.21);
    float drape=smin(tube*.69,shoulder,.079);
    vec3 hem=v+vec3(0,.082,0);
    drape=min(drape,sdTorus(hem,vec2(.186,.034)));
    drape=smoothSubtract(drape,band-.003,.026);
    if(drape<res.x) res=vec2(drape,SLEEVE);

    vec3 a=armSpace(p);
    float arm=sdRoundCone(a,.165,.131,.324);
    arm=smin(arm,sdEllipsoid(a-vec3(0,.162,-.016),vec3(.164,.233,.139)),.049);
    vec3 paw=a-vec3(0,.433,.045);
    paw.yz=rot2(-.254)*paw.yz;
    arm=smin(arm,pawForm(paw),.066);
    float dewclaw=sdEllipsoid(paw-vec3(-.117,-.046,.089),vec3(.059,.069,.063));
    arm=smin(arm,dewclaw,.045);
    if(arm<res.x) res=vec2(arm,ARM);
    return res;
}

// Paint masks use world-space pixel widths, even inside material branches.
float paint(float d,float px) { return 1.0-smoothstep(-px,px,d); }
void leafGold(inout vec3 c,inout float metal,float mask) {
    c=mix(c,gilt,mask);
    metal=mix(metal,1.,mask);
}
void blossom(vec2 p,float px,inout vec3 c,inout float metal) {
    float a=atan(p.y,abs(p.x)+1e-6);
    if(p.x<0.) a=3.14159265-a;
    float r=length(p);
    float edge=r-.082-.019*cos(5.*a)+.005*cos(10.*a);
    float petals=paint(edge,px);
    c=mix(c,red*(1.+.42*cos(5.*a)),petals);
    metal*=1.-petals;
    float line=min(abs(edge)-.005,r-.018);
    line=min(line,max(abs(sin(5.*a))*r-.0025,r-.046));
    leafGold(c,metal,paint(line,px));
}
void material(float id,vec3 p,float footprint,out vec3 albedo,out float rough,out float metal){
    float m=floor(id), px=footprint*.72;
    metal=0.;
    rough=.235;
    vec3 c=ivory;
    vec3 q=vec3(abs(p.x),p.yz);
    if(m==PETAL){
        c=mix(vec3(.749,.132,.141),vec3(1.,.706,.642),smoothstep(.0,.016,p.y));
        rough=.61;
    }else if(m==MAT_FLOOR){
        float check=filteredChecker(p.xz*1.45,vec2(footprint*1.45));
        // A sawn growth cone and knot. Use the grazing footprint to
        // suppress latewood and pores before they become subpixel.
        vec2 w=rot2(-.353)*p.xz;
        vec2 knot=(w-vec2(-1.61,.173))*vec2(.76,1.96);
        float burl=length(knot);
        float warp=.16*valueNoise(w*1.28)+.048*valueNoise(w*3.91);
        float heart=length(vec2(.286*w.x,w.y+.31+warp));
        heart+=.18*exp(-3.*burl)+.007*valueNoise(w*15.);
        float fine=1.-smoothstep(.005,.023,footprint);
        float grain=.48+.27*sin(52.*heart+5.*valueNoise(w*2.));
        grain+=.16*valueNoise(vec2(5.*w.x,67.*heart));
        grain+=fine*.19*sin(183.*heart);
        grain*=1.-.58*exp(-10.*burl);
        c=mix(vec3(.033,.009,.004),vec3(.109,.039,.016),grain)*(.93+.10*check);
        c*=.83+.32*valueNoise(w*vec2(4.,28.));
        rough=.32+.125*grain;
    }else if(m==MAT_PLINTH){
        c=vec3(.047,.0028,.001)*(.71+.68*valueNoise(p*vec3(9,87,12)));
        leafGold(c,metal,paint(abs(p.y-.148)-.003,px));
        float radius=length(p.xz*vec2(1.,1.24));
        if(p.y>.20){
            float rule=abs(abs(radius-.915)-.025)-.005;
            // Sparse powdered gold between the two rings of lacquer.
            vec2 uv=vec2(atan(p.z,p.x+1.e-5)*.92,radius);
            float flakes=.56*smoothstep(.43,.86,valueNoise(uv*88.));
            leafGold(c,metal,max(paint(rule,px),flakes*paint(abs(radius-.915)-.02,px)));
        }
        float edgeWear=smoothstep(1.001,1.013,radius)*smoothstep(.36,.92,valueNoise(p*vec3(68.,183.,71.)));
        c=mix(c,vec3(.21,.066,.016),edgeWear*.142);
        rough=.195+.14*edgeWear+.05*valueNoise(p*68.);
    }else if(m==MAT_GOLD){
        c=gilt;
        metal=1.;
        vec3 b=pendant(p);
        float lathe=valueNoise(vec2(21.*p.x,155.*(p.y>.26?b.y:p.y)));
        rough=.23+.12*lathe;
        c*=.75+.43*lathe;
        if(p.y>.26){
            float angle=atan(b.z,b.x+1e-6);
            float chase=abs(b.y-.012*sin(12.*angle))-.004;
            float border=abs(abs(b.y)-.032)-.004;
            float patina=paint(min(chase,border),px);
            c*=mix(vec3(1.,.82,.62),vec3(.43,.215,.086),patina);
            if(b.y<.062 && length(b.xz)<.092-.31*b.y) c*=.23;
            rough+=.082*patina;
        }
    }else if(m==LINING){
        c=vec3(.87,.391,.071);
        metal=.77;
        rough=.32;
    }else if(m==COLLAR){
        float y=p.y-1.099+.054*p.z+.035*p.z*p.z;
        float braid=sin(143.*p.x+109.*y)*sin(84.*y-177.*p.x);
        c=red*(.68+.134*braid);
        rough=.48;
        float ridge=length(vec2(length(p.xz*vec2(.915,1.))-.504,abs(y)-.052));
        leafGold(c,metal,paint(ridge-.013,px));
    }else if(m==SLEEVE){
        vec3 v=sleeveSpace(p);
        float threads=sin(247.*v.y+21.*v.x)*sin(253.*v.x+37.*v.z);
        c=vec3(.005,.067,.073)*(.94+.192*threads);
        rough=.62;
        // Gilt leaf stitches follow the grain on each gathered cuff.
        float arc=atan(v.x,v.z+1.e-6);
        float lattice=.197*arc;
        vec2 sprig=vec2(mod(lattice+.067,.134)-.067,v.y+.245);
        sprig.x=abs(sprig.x);
        sprig=rot2(-.73)*(sprig-vec2(.021,.008));
        float leaf=length(sprig*vec2(.52,1.))-.013;
        float thread=paint(leaf,px)*smoothstep(.05,.12,abs(v.z))*smoothstep(-.33,-.293,v.y);
        c=mix(c,vec3(.49,.274,.082)*(.82+.148*threads),thread);
        float y=v.y+.082;
        float cuffMask=1.-smoothstep(.209,.227,length(v.xz));
        c=mix(c,red*.58,cuffMask*paint(abs(y)-.037,px));
        leafGold(c,metal,cuffMask*paint(abs(abs(y)-.026)-.005,px));
        leafGold(c,metal,cuffMask*paint(abs(y+.078+.014*cos(42.*v.x))-.003,px));
    }else if(m==ARM || m==PAWS){
        c=ivory;
        if(m==ARM){
            vec3 a=armSpace(p);
            float spot=length(a-vec3(.137,.129,-.051))-.138+.008*valueNoise(a*32.);
            c=mix(c,vec3(.817,.192,.031),paint(spot,px));
            leafGold(c,metal,paint(abs(spot)-.004,px));
        }
    }else{
        float w=fract(id)/.99;
        vec3 jade=srgbToLinear(vec3(.017,.263,.274));
        c=mixOklab(jade,ivory,w);
        if(p.y<1.08){
            // Staggered scallops wrap around the ceramic coat.
            float u=.51*atan(p.x,p.z+1e-6);
            float wave=1.;
            for(int i=0;i<2;i++){
                vec2 cell=mod(vec2(u,p.y)+float(i)*vec2(.104,.071),vec2(.208,.142));
                float radius=length(cell-vec2(.104,0));
                wave=min(wave,max(abs(mod(radius+.012,.024)-.012)-.002,abs(radius-.072)-.036));
            }
            c=mix(c,vec3(.10,.33,.28),.161*paint(wave,px));
            if(p.z>.38 && p.y>.43){
                float twig=sdSegment(p.xy,vec2(-.304,.823),vec2(-.032,.602));
                twig=min(twig,sdSegment(p.xy,vec2(-.032,.602),vec2(.166,.562)));
                twig=min(twig,sdSegment(p.xy,vec2(-.155,.684),vec2(.20,.746)));
                leafGold(c,metal,paint(twig-.006,px));
                blossom(p.xy-vec2(-.155,.684),px,c,metal);
                blossom(rot2(.4)*(p.xy-vec2(.088,.58))*1.25,px*1.25,c,metal);
                blossom((p.xy-vec2(.20,.746))*1.68,px*1.68,c,metal);
            }
        }else{
            vec3 ear=earSpace(p);
            float brush=.008*(valueNoise(p*61.)-.5)+.013*(valueNoise(p*12.)-.5);
            float marking=length(p-vec3(.42,1.98,.187))-.337+brush;
            c=mix(c,vec3(.82,.204,.027),paint(marking,px));
            c=mix(c,vec3(.017,.029,.036),paint(length(p-vec3(-.47,1.97,.19))-.355+brush,px));
            if(ear.z>0.){
                float well=sdRoundCone(ear*vec3(1.,1.,1.42)-vec3(0,.104,.189),.137,.043,.211);
                c=mix(c,vec3(.94,.138,.071),paint(well-.009,.012));
            }
            if(p.z>.12){
                vec2 tuft=rot2(.25)*(q.xy-vec2(.076,1.88));
                float stripe=min(length(tuft*vec2(1,.48))-.017,length((q.xy-vec2(0,1.86))*vec2(1,.42))-.021);
                leafGold(c,metal,paint(stripe,px));
                vec2 f=q.xy-vec2(.253,1.537)+.23*brush;
                float taper=1.-smoothstep(.012,.123,abs(f.x));
                float eye=length(vec2(max(abs(f.x)-.101,0.),f.y-.044+6.*f.x*f.x))-.01-.011*taper;
                float mouth=abs(length(q.xy-vec2(.06,1.427))-.06)-.009;
                mouth=max(mouth,p.y-1.435);
                mouth=min(mouth,sdSegment(q.xy,vec2(0,1.425),vec2(0,1.466))-.009);
                vec2 cheek=q.xy-vec2(.389,1.419);
                c=mix(c,vec3(.98,.14,.065),.86*paint(length(cheek*vec2(.70,1))-.064+brush,.014));
                float whisker=1.;
                float freckles=min(length(q.xy-vec2(.158,1.427)),length(q.xy-vec2(.207,1.411)));
                freckles=min(freckles,length(q.xy-vec2(.167,1.385)));
                c=mix(c,vec3(.266,.065,.019),paint(freckles-.008,px));
                for(int i=-1;i<=1;i++){
                    float j=float(i);
                    float along=clamp((cheek.x+.012)/(.197-.02*j*j),0.,1.);
                    vec2 stroke=vec2(-.012+(.197-.02*j*j)*along,
                       .029*j+(.047*j-.012)*along+.027*along*along);
                    whisker=min(whisker,length(cheek-stroke)-mix(.011,.002,along));
                }
                c=mix(c,ink,paint(min(eye,min(mouth,whisker)),px));
                c=mix(c,red,paint(length((q.xy-vec2(0,1.466))*vec2(.68,1.))-.029,px));
            }
        }
    }
    vec3 clay = m==ARM ? armSpace(p) : p;
    if(m==ARM || m==PAWS || m==MAT_GLAZE){
        // Broken hairlines in translucent glaze. The coarser fired pigment
        // pools independently of the outer varnish.
        vec2 coord=clay.xy+clay.z*vec2(.31,-.17);
        float pool=valueNoise(clay*13.);
        float enamel=valueNoise(clay*51.);
        vec2 warp=vec2(valueNoise(coord*28.),valueNoise(coord*35.+4.));
        float edge=voronoiBorder(coord*11.+.18*warp+.034*enamel,1.).x;
        float craze=paint(edge-.012,px*12.)*smoothstep(.22,.78,pool);
        c*=1.+.105*(pool-.5)+.072*(enamel-.5)-.274*craze;
        rough=.132+.08*enamel+.081*craze;
    }
    albedo=c;
}

// Paper lantern, shelves and a backlit lattice at different depths.
// Blur widths are in each plane's coordinates, increasing with distance.
float softBox(vec2 p,vec2 b,float blur){
    vec2 d=abs(p)-b;
    return paint(length(max(d,0.))+min(max(d.x,d.y),0.),blur);
}
vec3 lantern(vec3 bg,vec2 q,float blur){
    float bulb=length(vec2(q.x,max(abs(q.y)-.143,0.)));
    float radius=.274-.06*q.y*q.y;
    float paper=paint(bulb-radius,blur);
    float ribs=.95-.19*pow(.5+.5*cos(q.y*113.+2.2*q.x*q.x),3.);
    float side=clamp(1.-bulb*bulb*12.,.0,1.);
    vec3 color=mix(vec3(.33,.012,.002),vec3(2.12,.194,.014),side);
    color*=ribs*(.86+.19*valueNoise(q*vec2(19,7)));
    // Painted double stripe and a five-lobed plum crest.
    float stripe=paint(abs(abs(q.y)-.279)-.021,blur);
    stripe+=.78*paint(abs(abs(q.y)-.225)-.006,blur*.69);
    vec2 f=q-vec2(.036,.006);
    float phaseAngle=atan(f.y,f.x+1e-6);
    float petals=length(f)-.085-.023*cos(5.*phaseAngle);
    float crest=paint(abs(length(f)-.142)-.012,blur*.72);
    crest=max(crest,paint(petals,blur)*(1.-paint(length(f)-.028,blur*.61)));
    color=mix(color,vec3(.063,.005,.001),clamp(stripe+crest,0.,1.)*.962);
    float cap=softBox(vec2(q.x,abs(q.y)-.417),vec2(.145,.043),blur);
    float cord=softBox(q,vec2(.012,.97),blur);
    bg=mix(bg,vec3(.011,.004,.003),cord);
    bg=mix(bg,color,paper);
    float trim=paint(abs(abs(abs(q.y)-.417)-.031)-.005,blur*.61);
    vec3 end=vec3(.011,.003,.002)+vec3(.105,.037,.008)*exp(-23.*abs(q.x+.091));
    bg=mix(bg,end+trim*vec3(.168,.053,.014),cap);
    float tassel=softBox(q-vec2(0,-.544),vec2(.025,.074),blur);
    bg=mix(bg,vec3(.25,.014,.003),tassel);
    return bg+vec3(.102,.017,.001)*exp(-8.*max(bulb-.222,0.));
}
// A row of nested tea bowls catches the spill from the paper lantern.
vec3 bowls(vec3 wall,vec2 q,float blur){
    float rim=abs(q.x)-.122;
    for(int i=0;i<3;i++){
        float y=q.y-.036*float(i);
        float side=rim-.78*y;
        float mask=paint(max(side,abs(y+.045)-.046),blur);
        float line=paint(abs(y)-.008,blur);
        vec3 porcelain=vec3(.037,.023,.016)+
            vec3(.21,.088,.035)*exp(-17.*abs(q.x+.048));
        wall=mix(wall,porcelain+line*vec3(.31,.133,.054),mask);
    }
    return wall;
}
vec3 setting(vec3 ro,vec3 rd){
    vec2 slope=rd.xy/min(-.001,rd.z);
    vec2 q=(ro.xy+(-3.3-ro.z)*slope-vec2(.879,1.04))*.43;
    vec2 pane=q-vec2(1.68,.17);
    float backing=softBox(pane,vec2(.65,.69),.044);
    vec2 cell=abs(mod(pane+vec2(.157,.094),vec2(.314,.188))-vec2(.157,.094));
    float grate=paint(min(cell.x,cell.y)-.018,.033);
    float shade=valueNoise(4.*q)+.4*valueNoise(11.*q);
    vec3 sky=mix(vec3(.012,.045,.048),vec3(.139,.306,.368),smoothstep(.32,1.12,shade));
    vec3 room=mix(vec3(.017,.005,.003),sky,backing*(1.-.81*grate));
    float beam=softBox(q-vec2(1.534,0),vec2(.069,1.5),.034);
    room=mix(room,vec3(.019,.007,.004),beam);
    // Warm shelves recede towards the left.
    vec2 timber=vec2(q.x,mod(q.y+.53,.445)-.2225);
    float shelf=softBox(timber,vec2(2.7,.029),.028);
    if(q.x<.48){
        room=vec3(.027,.008,.004)*(.51+.43*cos(26.*q.x));
        room+=vec3(.075,.025,.008)*exp(-7.*abs(timber.y))*valueNoise(q*6.);
        room=mix(room,vec3(.009,.003,.002),shelf);
        room=bowls(room,q-vec2(-.801,-.19),.023);
        room=bowls(room,(q-vec2(-1.6,-.19))*1.27,.029);
    }
    vec2 back=(ro.xy+(-2.5-ro.z)*slope-vec2(.691,1.07))*.462;
    // A second paper screen sits in shadow behind the raised paw.
    float panel=softBox(q-vec2(.734,.16),vec2(.241,.695),.039);
    room=mix(room,vec3(.016,.040,.046)*(.76+.33*cos(34.*q.x)),panel);
    room=lantern(room,(back-vec2(-.739,.50))*1.86,.055);
    vec2 front=(ro.xy+(-1.34-ro.z)*slope-vec2(.36,1.07))*.546;
    room=lantern(room,(front-vec2(-1.229,.181))*1.09,.021);
    return room;
}

// Soft-edged strip lights and black flags reflected in fired glaze and gold.
vec3 studio(vec3 r,float rough){
    float blur=rough*rough*1.7;
    vec3 env=simpleSky(r,SUN_DIR)*.18;
    vec2 pane=r.zy/max(.2,-r.x);
    float frame=max(abs(pane.x-.4)-.39,abs(pane.y-.77)-.485);
    float bars=min(abs(pane.x-.14),abs(pane.y-.57));
    float card=paint(frame,blur)*(1.-.82*paint(bars-.038,blur));
    env+=vec3(6.6,5.2,4.1)*card*smoothstep(.22,.57,-r.x);
    env+=vec3(5.8,8.6,12.)*paint(abs(r.z+.565)-.217,blur)*smoothstep(.29,.79,r.x)*smoothstep(-.42,.29,r.y);
    env+=vec3(1.25,.49,.18)*exp(-15.*abs(r.y+.42));
    env+=vec3(6.,1.,.12)*paint(length(r-vec3(-.65,.21,-.73))-.193,blur);
    env+=vec3(4.,2.,.85)*paint(length(r-vec3(.52,.75,.4))-.114,blur);
    return env;
}
vec3 render(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    float an = -.269 + .026*sin(.47*iTime);
    vec3 ro = vec3(5.92 * sin(an), 1.802, 5.92 * cos(an));
    vec3 ta = vec3(.035, 1.068, 0.0);
    mat3 cam = cameraMatrix(ro, ta, 0.0);
    vec3 rd = cameraRay(cam, uv, FOCAL);

#if DEBUG_MODE == 1
    return debugDistance(map(vec3(uv.x * 1.6, uv.y * 1.6 + 0.9, 0.0)).x);   // slice at z = 0
#endif

    vec3 sky=setting(ro,rd);
    float lens=exp(-.288*dot(uv,uv));
    vec3 hit = raymarch(ro, rd, 0.1, 30.0, .75);
#if DEBUG_MODE == 4
    return debugHeat(hit.z / float(RAYMARCH_MAX_STEPS));
#endif
    if (hit.x < 0.0) {
#if DEBUG_MODE == 0
        return sky*lens;
#else
        return vec3(0.);
#endif
    }

    float t = hit.x;
    vec3 p = ro + rd * t;
    vec3 n = calcNormal(p, 0.0004 * t);
    vec3 v = -rd;
    vec3 albedo;
    float rough, metal;
    material(hit.y, p, t * 2.0 / (iResolution.y * FOCAL), albedo, rough, metal);

    float sha = softShadow(p + n * 0.002, SUN_DIR, 0.01, 8.0, 6.5);
    float ao = mix(.092,1.,calcAO(p,n,.236));
    ao*=.59+.41*calcAO(p,n,.49);
    if(hit.y==MAT_PLINTH && n.y>.5){
        float gap=length(vec2(abs(p.x)-.344,p.z-.404)*vec2(1.,.92))-.153;
        ao*=.15+.85*smoothstep(-.01,.14,min(gap,length(p.xz)-.465));
    }
    // Shallow orange peel in the clear coat, limited to the reflected image.
    vec3 local = floor(hit.y)==ARM ? armSpace(p) : p;
    if(hit.y==MAT_GOLD && length(pendant(p))<.24) local=pendant(p);
    float ripple=valueNoise(local*33.)-.5;
    if(hit.y==MAT_GOLD) ripple=.65*(valueNoise(vec2(local.x*18.,local.y*307.))-.5);
    if(hit.y==MAT_FLOOR) ripple=.26*(valueNoise(p.xz*vec2(4.,93.))-.5);
    vec3 refl = reflect(rd, normalize(n+vec3(.046,-.035,.026)*ripple));
    vec3 f0 = mix(vec3(0.04), albedo, metal);

    // Approximate a broad key by wrapping a little diffuse light around
    // the terminator. Keep the metallic highlights on the geometric normal.
    vec3 key = shadePBR(n, v, SUN_DIR, albedo, max(.245,rough), metal) * SUN_COLOR * sha;
    float porcelain=float(floor(hit.y)==MAT_GLAZE || hit.y==ARM || hit.y==PAWS);
    float wrap=exp(-4.*abs(dot(n,SUN_DIR)));
    key+=.104*albedo*(1.-metal)*SUN_COLOR*sha*wrap;
    // Light scattered under the clear coat is tinted by the fired clay.
    key+=porcelain*albedo*(1.-metal)*vec3(.29,.155,.071)*ao*
         (.36+.64*wrap)*max(0.,dot(v,n));
    vec3 fill = albedo * (1.0 - metal) * hemisphereLight(n, SKY_FILL, GROUND_FILL) * ao;
    vec3 spec = envBRDFApprox(f0, max(dot(n, v), 0.0), rough) * studio(refl,rough)
              * ao * (hit.y==SLEEVE || hit.y==COLLAR ? .14 : 1.);
    if(hit.y==MAT_FLOOR) spec*=.44;
    if(hit.y==SLEEVE || hit.y==COLLAR){
        // Grazing silk sheen, with a warm response from couched thread.
        spec+=ao*(.016+.072*pow(1.-clamp(dot(n,v),0.,1.),3.))*sqrt(albedo);
        spec+=metal*albedo*vec3(.43,.327,.2)*(.6+.4*ao);
    }
    if(floor(hit.y)==MAT_GLAZE){
        float leaf=valueNoise(p*135.);
        spec+=metal*albedo*vec3(.49,.36,.23)*(.47+.91*leaf)*ao;
    }
    vec3 bounceDir = normalize(vec3(-SUN_DIR.x, 0.0, -SUN_DIR.z));
    vec3 bounce = albedo * (1.0 - metal) * vec3(.093,.061,.033) * clamp(dot(n, bounceDir), 0.0, 1.0) * ao;

    // Approximate two short diffuse paths, sleeve to cheek and
    // lacquer to porcelain. Let the contact occlusion localize them.
    bounce+=albedo*(1.-metal)*(1.-ao)*(.25+.75*ao)*
        mix(vec3(.21,.049,.021),vec3(.026,.106,.092),smoothstep(.48,1.,p.y));
    fill += albedo * vec3(.152,.387,.501) * max(0.,dot(n, normalize(vec3(.8,.4,-1.)))) * ao * (1.-metal);
#if DEBUG_MODE == 2
    return debugNormal(n);
#elif DEBUG_MODE == 3
    return debugIdColor(floor(hit.y));
#elif DEBUG_MODE == 5
    return vec3(sha, ao, fract(hit.y) / 0.99);
#elif DEBUG_MODE == 6
    return vec3(luminance(key), luminance(fill + bounce), luminance(spec));
#endif

    vec3 col = key + fill + spec + bounce;
    if(hit.y==MAT_FLOOR){
        float streak=.21+.79*valueNoise(rot2(-.353)*p.xz*vec2(7.,33.));
        col+=streak*(vec3(.37,.049,.005)*exp(-3.4*abs(p.x+1.58-.18*p.z))+
                       vec3(.027,.061,.087)*exp(-3.*abs(p.x-1.57+.25*p.z)));
    }

    // Trace the nearest reflection in the lacquered counter. Its low
    // grazing angle catches the stepped plinth and the brass reveal.
    if(hit.y==MAT_FLOOR && p.z>0. && abs(p.x)<1.17){
        vec3 mirror=normalize(refl+vec3(.009,.041,.011)*ripple);
        vec3 secondary=raymarch(p+vec3(0,.008,0),mirror,.009,3.,.84);
        if(secondary.x>0.){
            vec3 tint=secondary.y==MAT_GOLD ? vec3(.297,.115,.021) : vec3(.052,.003,.001);
            col=mix(col,tint,.61*exp(-1.6*secondary.x));
        }
    }
    if(floor(hit.y)==MAT_GLAZE) col*=.48+.52*smoothstep(.207,.249,p.y);
    if(hit.y==MAT_FLOOR) col*=.26+.74*smoothstep(.0,.52,length(p.xz*vec2(1.,1.24))-.934);
    return mix(col, sky, distanceFog(max(t-7.,0.), 1.57)) * lens;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 acc = vec3(0.0);
    for (int i = 0; i < AA; i++) {
        vec3 c = render(fragCoord + (AA > 1 ? aaOffset(i) : vec2(0.0)));
#if DEBUG_MODE == 0
        c = tonemapAgX(c * EXPOSURE);   // tonemap per sample so bright edges antialias
#endif
        acc += c;
    }
    vec3 col = acc / float(AA);
#if DEBUG_MODE == 0
    col = linearToSrgb(col) + ditherTPDF(fragCoord, iFrame);
#endif
    fragColor = vec4(col, 1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
