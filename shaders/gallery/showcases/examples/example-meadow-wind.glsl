#version 300 es
// Meadow Wind | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-meadow-wind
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
// Wind-swept meadow with near bent grass blades, far ground cover, and an analytic recovering contact trail.
// Demonstrates rest-pose wind + contact deformation across a smooth geometry-to-cover LOD transition.
// @render time=2.2
// @variant DEBUG_MODE=3
// @variant DEBUG_MODE=5

#define DEBUG_MODE 0   // 0 final | 3 LOD & contact mask | 5 contact displacement & weight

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

// ---- shader-skills library: intersect ----
// Ray vs sphere centered at c with radius r. Returns vec2(tNear, tFar), or vec2(-1) on a miss. Uses the precision-friendly form that measures from the closest point on the ray.
vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    vec3 qc = oc - b * rd;
    float h = r * r - dot(qc, qc);
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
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
// Energy-conserving wrap diffuse: light wraps past the terminator by w (0 = Lambert, 0.5 = soft).
float wrapDiffuse(vec3 n, vec3 l, float w) {
    return max((dot(n, l) + w) / ((1.0 + w) * (1.0 + w)), 0.0);
}
// Hemisphere light: sky color from above blended to ground color from below.
vec3 hemisphereLight(vec3 n, vec3 skyColor, vec3 groundColor) {
    return mix(groundColor, skyColor, 0.5 + 0.5 * n.y);
}
// Fast translucency (Barre-Brisebois and Bouchard 2011): light passing through thin parts, seen from the back. distortion bends the light along the normal (0.2-0.5). thickness is 0 (thin) .. 1 (thick); see sdfThickness.
float translucency(vec3 n, vec3 v, vec3 l, float distortion, float power, float thickness) {
    vec3 h = normalize(l + n * distortion);
    return pow(clamp(dot(v, -h), 0.0, 1.0), power) * (1.0 - thickness);
}

// ---- shader-skills library: foliage ----
// Harmonic transfer response of a damped spring at frequency ratio n / 3.35.
float foliageSpringHarmonic(float phase, float n) {
    float ratio = n / 3.35;
    float realPart = 1.0 - ratio * ratio;
    float loss = 2.0 * 0.24 * ratio;
    return (realPart * cos(n * phase) + loss * sin(n * phase))
         / (realPart * realPart + loss * loss);
}
// Orthonormal bending frame whose Z column points along axis and Y column aligns with the transverse part of bendDir. Falls back cleanly when bendDir is zero or parallel to axis.
mat3 foliageWindFrame(vec3 axis, vec3 bendDir) {
    float axisLen = length(axis);
    vec3 z = axisLen > 1e-6 ? axis / axisLen : vec3(0.0, 0.0, 1.0);
    vec3 y = bendDir - z * dot(bendDir, z);
    float bendLen2 = dot(bendDir, bendDir);
    if (dot(y, y) <= 1e-10 * max(bendLen2, 1e-10)) {
        vec3 ref = abs(z.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        y = ref - z * dot(ref, z);
    }
    y = normalize(y);
    return mat3(cross(y, z), y, z);
}
// Periodic wind gust response: vec3(dimensionless bend, axial roll radians, dimensionless edge flutter). intensity in [0,1], period in seconds. Returns zero when period <= 0 or intensity <= 0.
vec3 foliageWindGust(float seconds, float period, float intensity, float flutterPhase) {
    float strength = clamp(intensity, 0.0, 1.0);
    if (strength <= 0.0 || period <= 0.0) return vec3(0.0);
    float phase = TAU * (mod(seconds, period) / period);
    float gust = 0.5 - 0.5 * cos(phase);
    gust *= gust;
    gust *= gust;
    float bend = (35.0 - 56.0 * foliageSpringHarmonic(phase, 1.0)
                + 28.0 * foliageSpringHarmonic(phase, 2.0)
                - 8.0 * foliageSpringHarmonic(phase, 3.0)
                + foliageSpringHarmonic(phase, 4.0)) / 128.0;
    float load = strength * gust;
    float flutter = smoothstep(0.18, 0.76, load);
    return vec3(strength * bend,
                0.16 * load + 0.43 * flutter * sin(8.0 * phase + flutterPhase - 0.55),
                flutter * sin(8.0 * phase + flutterPhase - 1.18));
}
// Feed contact displacement and trample weight into a rest-pose wind vector. Damps ambient wind sway and twist under heavy contact and adds the contact push. Returns vec4(combinedDispXZ, dampedRoll, flatten in [0,1]).
vec4 foliageCombineWindContact(vec2 windBendXZ, float windRoll, vec2 contactDispXZ, float contactWeight) {
    float w = clamp(contactWeight, 0.0, 1.0);
    vec2 totalXZ = windBendXZ * (1.0 - 0.75 * w) + contactDispXZ;
    float roll = windRoll * (1.0 - 0.80 * w);
    return vec4(totalXZ, roll, w);
}
// Deform a rest-pose point along frame[2] over [0, span] with tip bend pose.x, twist pose.y, and vertical flatten [0,1]. Coordinates behind the anchor (local z <= 0) stay fixed. Exact inverse is foliageRestPoint.
vec3 foliageDeformPoint(vec3 point, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return point;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return point;
    float s = smoothstep(0.0, span, p.z);
    if (pose.y != 0.0) p.xy = rot2(pose.y * s) * p.xy;
    p.xy += vec2(0.0, pose.x * s);
    p.z *= scaleZ;
    return anchor + frame * p;
}
// Apply the inverse-transpose Jacobian of foliageDeformPoint to a unit rest-pose normal. Pass the undeformed point and its unit normal in the same coordinate space as anchor and frame.
vec3 foliageDeformNormal(vec3 point, vec3 normal, vec3 anchor, mat3 frame, float span, vec2 pose, float flatten) {
    float scaleZ = 1.0 - 0.42 * clamp(flatten, 0.0, 1.0);
    if (span <= 0.0 || (all(equal(pose, vec2(0.0))) && scaleZ == 1.0)) return normal;
    vec3 p = transpose(frame) * (point - anchor);
    if (p.z <= 0.0) return normal;
    float u = clamp(p.z / span, 0.0, 1.0);
    float slope = 6.0 * u * (1.0 - u) / span;
    float angle = pose.y * smoothstep(0.0, span, p.z);
    vec2 radial = pose.y != 0.0 ? rot2(angle) * p.xy : p.xy;
    vec2 shear = slope * (pose.y * vec2(-radial.y, radial.x) + vec2(0.0, pose.x));
    vec3 n = transpose(frame) * normal;
    if (pose.y != 0.0) n.xy = rot2(angle) * n.xy;
    n.z = (n.z - dot(n.xy, shear)) / scaleZ;
    return normalize(frame * n);
}
// Tilt a far ground-cover normal in the direction of total grass bend (contact + wind) for LOD continuity.
vec3 foliageCoverNormal(vec3 groundNormal, vec2 totalDispXZ, float contactWeight, float tiltStrength) {
    float scale = max(tiltStrength, 0.0) * (0.45 + 0.55 * clamp(contactWeight, 0.0, 1.0));
    vec3 tilted = groundNormal + vec3(totalDispXZ.x, 0.0, totalDispXZ.y) * scale;
    float len = length(tilted);
    return len > 1e-6 ? tilted / len : vec3(0.0, 1.0, 0.0);
}
// Ambient-occlusion brightness factor for crushed/trampled ground cover in [minAO, 1].
float foliageCoverAO(float contactWeight, float minAO) {
    float floorAO = clamp(minAO, 0.0, 1.0);
    return mix(1.0, floorAO, clamp(contactWeight, 0.0, 1.0));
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

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// ---- art controls ----
const float WIND_STRENGTH = 0.70;
const float LOD_BOUNDARY = 9.5;
const float SUN_AZIMUTH = 0.78;
const float PROBE_RADIUS = 0.42;

const float MEADOW_CELL = 0.44;
const float MEADOW_BLADE_H = 0.48;
const float MEADOW_MAX_Y = 0.40;
const float CONTACT_RAD = 0.96;

float meadowHeight(vec2 xz) {
    return 0.24 * sin(0.17 * xz.x + 0.30) * cos(0.15 * xz.y - 0.20)
         + 0.16 * (valueNoise(xz * 0.14) - 0.5);
}

vec3 meadowNormal(vec2 xz) {
    float e = 0.06;
    float hx = meadowHeight(xz + vec2(e, 0.0)) - meadowHeight(xz - vec2(e, 0.0));
    float hz = meadowHeight(xz + vec2(0.0, e)) - meadowHeight(xz - vec2(0.0, e));
    return normalize(vec3(-hx, 2.0 * e, -hz));
}

// The seven-second path is viewed from the touchline. In the rotating
// radial frame the no-slip angular velocity is constant (see leather).
const float TRACK = 1.71;
const vec2 PITCH = vec2(0.0, 5.12);
float phaseAt(float t) { return TAU * (t - 1.70) / 7.0; }
vec2 meadowProbePos(float t) {
    float a = phaseAt(t);
    return PITCH + TRACK * vec2(sin(a), -cos(a));
}

// Closest point on the swept arc gives continuous age even at high speed.
// Combine the wake and leading pressure footprint across the angle wrap.
vec3 meadowContactField(vec2 p, float t) {
    vec2 r = p - PITCH;
    float radius = length(r);
    if (abs(radius - TRACK) >= CONTACT_RAD || radius < 0.0001) return vec3(0);
    r /= radius;
    vec2 tangent = vec2(-r.y, r.x);
    float age = mod(phaseAt(t) - atan(r.x, -r.y), TAU) * (7.0 / TAU);
    float crossTrack = radius - TRACK;
    float pressure = 1.0 - smoothstep(0.15 * CONTACT_RAD, 0.57*CONTACT_RAD, length(p - meadowProbePos(t)));
    float band = 1.0 - smoothstep(0.15 * CONTACT_RAD, 0.54 * CONTACT_RAD, abs(crossTrack));
    float recovery = (1.0 + 3.35 * age) * exp(-3.35 * age);
    float weight = max(pressure, band * recovery);
    vec2 dir = normalize(tangent + r * (5.2 * crossTrack));
    return vec3(0.62 * weight * dir, weight);
}

vec2 meadowWind(vec2 worldXZ, float t) {
    vec2 dir = normalize(vec2(0.86, 0.51));
    vec3 g = foliageWindGust(t + dot(worldXZ, -dir) * 0.18, 4.8, clamp(WIND_STRENGTH, 0.0, 1.8) * 0.55, 0.0);
    float swirl = gradientNoise(worldXZ * 0.22 - dir * t * 0.45);
    vec2 perp = vec2(-dir.y, dir.x);
    return (dir * (g.x + 0.18 * WIND_STRENGTH) + perp * (0.31 * swirl * WIND_STRENGTH)) * 0.36;
}

struct Blade {
    float depth;
    float v;
    float u;
    float tint;
    float seed;
    float floret;
    float age;
    vec3 normal;
    vec3 contact;
};

// Walk rows in +Z. Expand each row for bending in both axes, even beyond
// a nearer hit. Project segment endpoints onto the ray's transverse plane
// to solve the tapered ribbon intersection without assuming orthogonal axes.
Blade traceMeadowBlades(vec3 ro, vec3 rd, float limit, float t,
                        float lodStart, float lodEnd, vec3 probe) {
    Blade hit;
    hit.depth = limit;
    vec2 slope = rd.xy / rd.z;
    vec2 intercept = ro.xy - slope * ro.z;
    float reach = 0.49;
    float z0 = ro.z;
    if (slope.y < -0.001)
        z0 += max(0.0, (ro.y - MEADOW_MAX_Y - MEADOW_BLADE_H * 1.55) / -slope.y);
    float first = floor((z0 - reach) / MEADOW_CELL);
    for (int row = 0; row < 48; ++row) {
        float z = (first + float(row) + 0.5) * MEADOW_CELL;
        float pad = reach + 0.5 * MEADOW_CELL;
        if (z - pad > ro.z + min(hit.depth, lodEnd) * rd.z) break;
        vec2 rayXY = intercept + slope * z;
        float x0 = floor(rayXY.x / MEADOW_CELL);
        for (int j = -2; j <= 2; ++j) {
            vec2 id = vec2(x0 + float(j), first + float(row));
            vec2 center = (id + 0.5) * MEADOW_CELL;
            if (abs(center.x - rayXY.x) > pad * (1.0 + abs(slope.x))) continue;
            float y = meadowHeight(center);
            if (rayXY.y - pad * abs(slope.y) > y + 0.78) continue;
            float dist = length(center-ro.xz);
            float keep = 1.0 - smoothstep(lodStart, lodEnd, dist);
            if (keep <= 0.0) continue;
            vec2 wind = meadowWind(center, t);
            float patchH = valueNoise(center * 2.04);
            bool inTrack = abs(length(center - PITCH) - TRACK) < CONTACT_RAD + 0.32;
            for (int b = 0; b < 34; ++b) {
                vec3 h = hash33(vec3(id, float(b) * 13.7 + 1.1));
                vec2 rootXZ = center + (h.xy - 0.5) * MEADOW_CELL;
                float dx = rootXZ.x - intercept.x - slope.x * rootXZ.y;
                if (abs(dx) > reach * (1.0 + abs(slope.x))) continue;
                vec3 k = hash33(vec3(id.yx, float(b) + 26.8));
                float seed = float(k.z > 0.968 + 0.046*(0.5-patchH));
                float span = MEADOW_BLADE_H * (0.32 + 0.49*h.z + 0.27*patchH + (0.19+0.23*k.y)*seed);
                span *= mix(0.62, 1.0, keep);
                if (intercept.y + slope.y * rootXZ.y - abs(slope.y)*reach > y + span + 0.035) continue;
                if (!inTrack && abs(dx) > min(reach,span+0.038)*(1.0+abs(slope.x))) continue;
                vec3 root = vec3(rootXZ.x, meadowHeight(rootXZ) - 0.018, rootXZ.y);
                vec3 contact = inTrack ? meadowContactField(rootXZ, t) : vec3(0);
                float yaw = TAU * k.x;
                vec2 face = vec2(cos(yaw), sin(yaw));
                float flutter = 0.045 * WIND_STRENGTH * sin((3.4+0.9*k.y)*t + yaw + 2.8*z);
                vec4 combined = foliageCombineWindContact(wind*(0.66+0.8*h.z) + face*flutter,
                                                         0.0, contact.xy, contact.z);
                vec2 bend = combined.xy + face * span * (0.09 + 0.58*k.y) * (1.0-contact.z);
                float amount = min(length(bend), min(0.42, span * 0.93));
                float flatten = clamp(max(contact.z, 1.58*amount*amount/(span*span)), 0.0, 1.0);
                mat3 frame = foliageWindFrame(vec3(0,1,0), vec3(bend.x,0,bend.y));
                vec2 pose = vec2(amount,0);
                vec3 tip = foliageDeformPoint(root + vec3(0,span,0), root, frame, span, pose, flatten);
                float press = inTrack ? 1.0 - smoothstep(0.09, PROBE_RADIUS+0.09, length(rootXZ-probe.xz)) : 0.0;
                tip.y = mix(tip.y, root.y + 0.027, press);
                float width = mix(0.008,0.019,h.x);
                // Reject ribbons whose entire projected convex hull misses the ray.
                float tipX = tip.x-intercept.x-slope.x*tip.z;
                if (!inTrack && dx*tipX>0.0 && min(abs(dx),abs(tipX))>0.09) continue;
                vec3 prev = root;
                vec2 a = root.xy - intercept - slope * root.z;
                float arch = (1.0-press) * (0.085 + 0.295*k.y) * amount;
                vec2 bow = -frame[1].xz * amount * (0.26-0.18*flatten)
                           + face.yx*vec2(-1,1)*span*0.067*(h.y-0.5);
                // Four chords approximate a drooping leaf. Resolve the edge of
                // the contact patch at each node against the lower hemisphere.
                for (int seg = 0; seg < 4; ++seg) {
                    float l = 0.25*float(seg+1);
                    vec3 endP = mix(root,tip,l) + vec3(bow.x,arch,bow.y)*(4.0*l*(1.0-l));
                    vec3 delta = endP-probe;
                    float gap = length(delta);
                    if (gap < PROBE_RADIUS+0.008) {
                        vec3 away = normalize(delta + vec3(0,-0.00001,0));
                        endP = probe + away*(PROBE_RADIUS+0.008);
                        endP.y = max(endP.y,root.y+0.024);
                    }
                    vec2 e = endP.xy - intercept - slope * endP.z;
                    float f = -a.y / (abs(e.y-a.y) > 1e-6 ? e.y-a.y : 1e-6);
                    float u = mix(a.x,e.x,f);
                    a = e;
                    vec3 startP = prev;
                    prev = endP;
                    if (f < 0.0 || f > 1.0) continue;
                    float v = 0.25 * (float(seg)+f);
                    float twist = yaw + (k.y-0.38)*3.7*v + flutter*v;
                    float w = width * (1.0-v*v*v) * (0.3+0.7*abs(cos(twist)));
                    float floret = 0.0;
                    if (seed > 0.5) {
                        // Each husk inclines outwards. Alternating ranks extend
                        // into slender awns beyond the heavy part of the ear.
                        float spike = (v-0.60)*2.5;
                        float env = smoothstep(0.01,0.19,spike)*(1.0-smoothstep(0.45,1.0,spike));
                        float radius = abs(u)/(0.010+0.013*h.y);
                        float husk = fract((spike-radius*0.105)*(7.0+5.0*k.x)+0.5*step(0.0,u));
                        floret = env*(1.0-smoothstep(0.05,0.49,abs(husk-0.5)));
                        w = 0.0024*(1.0-smoothstep(0.8,1.0,v)) +
                            (0.011+0.013*h.y)*env*(0.28+0.63*floret+0.67*smoothstep(0.84,1.0,floret));
                    }
                    if (abs(u) > w || w < 1e-6) continue;
                    float d = (mix(startP.z,endP.z,f)-ro.z)/rd.z;
                    if (d >= hit.depth || d <= 0.0) continue;
                    vec3 p = ro + rd*d;
                    if (length(p-probe) < PROBE_RADIUS) continue;
                    hit.depth = d;
                    hit.u = u/w;
                    hit.v = v;
                    hit.tint = 0.58*fract(7.7*k.z)+0.42*patchH;
                    hit.seed = seed;
                    hit.age = h.z;
                    hit.floret = floret;
                    hit.contact = contact;
                    vec3 n = normalize(vec3(sin(twist)-0.42*hit.u,0.18,-abs(cos(twist))-0.21));
                    vec3 def = foliageDeformNormal(root+vec3(0,v*span,0),n,root,frame,span,pose,flatten);
                    vec3 tangent = normalize(tip-root+vec3(bow.x,arch,bow.y)*(4.0-8.0*v)+vec3(0,0.0001,0));
                    hit.normal = normalize(def*0.34+n-tangent*dot(tangent,n));
                }
            }
        }
    }
    return hit;
}

float traceMeadowGround(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    if (ro.y > MEADOW_MAX_Y + 0.02) {
        if (rd.y >= 0.0) return -1.0;
        t = max(t, (MEADOW_MAX_Y - ro.y) / rd.y);
    }
    float prevT = t;
    for (int i = 0; i < 40; i++) {
        t += clamp(0.18 + 0.055 * t, 0.18, 2.2);
        if (t > tMax) break;
        if ((ro.y + rd.y * t) - meadowHeight(ro.xz + rd.xz * t) <= 0.0) {
            float lo = prevT, hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if ((ro.y + rd.y * mid) - meadowHeight(ro.xz + rd.xz * mid) > 0.0) lo = mid; else hi = mid;
            }
            return 0.5 * (lo + hi);
        }
        prevT = t;
    }
    return -1.0;
}

// Haze separates successive wooded ridges. Angular coordinates keep the
// distant silhouettes stable as the foreground moves.
vec3 meadowSky(vec3 rd, vec3 sun) {
    vec2 p = rd.xy / max(rd.z,0.2);
    float glow = exp(-3.8*length(p-vec2(0.4*sun.x,0.14)));
    vec3 sky = mix(vec3(0.66,0.93,1.1),vec3(3.9,2.0,0.65),glow);
    for (int i=0; i<3; ++i) {
        float s = float(i);
        float x = p.x * (3.0+s) + s*12.7;
        float ridge = 0.062 - s*0.031 + 0.053*fbm(vec2(x,4),5) - 0.028*sin(x*1.7+1.2);
        float trees = valueNoise(vec2(x*48.0,s)) * 0.012;
        ridge -= 0.013*s*exp(-4.0*abs(p.x-0.06));
        vec3 hill = mix(vec3(0.35,0.52,0.58),vec3(0.028,0.102,0.094),0.5*s);
        hill *= 0.83+0.28*valueNoise(vec2(x*9.0,p.y*6.0));
        hill += vec3(1.6,0.78,0.22)*glow*(1.0-0.19*s);
        sky = mix(sky,hill,smoothstep(-0.005,0.005,ridge+trees-p.y));
    }
    return sky;
}

float shadowBall(vec3 p, vec3 center, vec3 sun) {
    vec3 toBall = center-p;
    float d = max(0.0,dot(toBall,sun));
    float penumbra = 0.008 + 0.048*d;
    return smoothstep(-penumbra,penumbra,length(toBall-sun*d)-PROBE_RADIUS);
}

float giltSprig(vec3 q) {
    vec3 center = normalize(vec3(-0.88,-0.21,0.42));
    if (dot(q,center)<0.92) return 0.0;
    vec3 right = normalize(cross(center,vec3(0,1,0)));
    vec2 p = vec2(dot(q,right),dot(q,cross(right,center)));
    float r = length(p);
    float d = min(abs(r-0.275)-0.006,abs(r-0.248)-0.002);
    d = min(d,max(abs(p.x)-0.007,abs(p.y)-0.19));
    for (int i=0; i<4; ++i) {
        vec2 leaf = rot2(-0.69)*(vec2(abs(p.x),p.y)-vec2(0.059,0.115-0.066*float(i)));
        d = min(d,(length(leaf*vec2(0.32,1))-0.019));
    }
    return 1.0-smoothstep(-0.005,0.006,d);
}

float latSafeAngle(vec2 v) {
    if (dot(v,v)<1e-12) return 0.0;
    return atan(v.y,v.x);
}

// The welt and six courses of hand stitching displace the actual
// silhouette. X is radial relief, Y is linen, Z is the hole or valley.
const vec3 POLE = vec3(0.75,0.55,0.39);
vec3 seamProfile(vec3 q) {
    vec3 pole = normalize(POLE);
    vec3 east = normalize(cross(pole,vec3(0,1,0)));
    vec3 north = cross(pole,east);
    float lat = dot(q,pole);
    float a = abs(lat);
    float joint = abs(dot(q,normalize(north-0.87*east)));
    float channel = exp(-joint*joint*14500.0)*smoothstep(0.12,0.16,a);
    if (a>0.19) return vec3(-0.004*channel,0,channel);
    float turns = latSafeAngle(vec2(dot(q,east),dot(q,north)))/TAU;
    a = abs(lat+0.003*sin(13.0*TAU*turns)+0.002*sin(31.0*TAU*turns));
    float row = min(2.0,floor(a/0.045));
    float tooth = 59.0*turns+row*0.17+0.23*sign(lat)
                +0.068*sin(TAU*turns*18.0+row*4.1)+0.054*cos(TAU*turns*7.0+row);
    vec3 rnd = hash33(vec3(mod(floor(tooth),61.0),row,sign(lat)));
    float x = fract(tooth)-0.5;
    float y = (a-0.045*(row+0.5))/0.045+(0.17+0.34*(rnd.z-0.5))*x+0.21*(rnd.x-0.5);
    vec2 cord = vec2(max(abs(x)-0.21-0.092*rnd.y,0.0)*2.3,y);
    float radius = length(cord)*(0.92+0.20*rnd.x);
    float stitch = 1.0-smoothstep(0.21,0.34,radius);
    float holes = length(vec2((abs(x)-0.46)*2.3,y));
    float hole = 1.0-smoothstep(0.07,0.42,holes);
    float welt = 0.029*(1.0-smoothstep(0.0,0.184,a));
    float valley = exp(-170.0*a);
    float thread = (0.011+0.007*rnd.y)*sqrt(max(0.0,1.0-radius*radius*10.0));
    return vec3(welt+thread-0.008*hole-0.008*valley-0.004*channel,stitch,
                max(max(hole,channel),valley));
}

// Inverse rotation in the turning frame of the circular trajectory.
mat3 ballFrame() {
    float a = phaseAt(iTime);
    vec3 r = vec3(sin(a),0,-cos(a));
    vec3 up = vec3(0,1,0);
    vec3 axis = normalize(r*TRACK/PROBE_RADIUS + up);
    vec3 ex = vec3(cos(a),0,sin(a));
    vec3 ey = cross(axis,ex);
    vec2 cs = rot2((a-phaseAt(2.2))*sqrt(1.0+TRACK*TRACK/(PROBE_RADIUS*PROBE_RADIUS))) * vec2(1,0);
    vec3 x = cs.x*ex + cs.y*ey;
    vec3 y = cross(axis,x);
    return mat3(x,y,axis);
}

float ballHit(vec3 ro, vec3 rd, vec3 probe, mat3 basis) {
    vec2 bounds = iSphere(ro,rd,probe,PROBE_RADIUS*1.052);
    if (bounds.x < 0.0) return -1.0;
    vec3 o = transpose(basis)*(ro-probe)/PROBE_RADIUS;
    vec3 d = transpose(basis)*rd;
    float t = bounds.x/PROBE_RADIUS;
    for (int i=0; i<38; ++i) {
        vec3 q = o+d*t;
        float h = length(q)-1.0-seamProfile(normalize(q)).x;
        if (h<0.00045) return t*PROBE_RADIUS;
        t += h*0.58;
        if (t*PROBE_RADIUS>bounds.y) break;
    }
    // A grazing ray can spend the whole budget following the welt.
    // Keep the solid core opaque even there.
    return iSphere(ro,rd,probe,PROBE_RADIUS*0.992).x;
}

vec3 leather(vec3 n, vec3 rd, vec3 sun, vec3 light, vec3 skyFill, mat3 basis) {
    vec3 q = transpose(basis)*n;
    vec3 tangent = normalize(cross(q,abs(q.y)<0.95 ? vec3(0,1,0) : vec3(1,0,0)));
    vec3 side = cross(q,tangent);
    vec3 detail = seamProfile(q);
    float eps = 0.0035;
    vec2 gradient = vec2(seamProfile(normalize(q+eps*tangent)).x-seamProfile(normalize(q-eps*tangent)).x,
                         seamProfile(normalize(q+eps*side)).x-seamProfile(normalize(q-eps*side)).x)/(2.0*eps);
    float stitch = detail.y;
    float scuff = fbm(q*6.0,4,2.1,0.55);
    float grain = valueNoise(q*104.0);
    float pits = smoothstep(0.60,0.85,grain);
    // Abrasions come in arcs around the roll axis. Their exposed
    // fibres catch warm light where the lacquer has worn away.
    vec3 brush = q;
    brush.xy = rot2(0.54)*q.xy;
    float scratches = smoothstep(0.65,0.83,valueNoise(brush*vec3(13,136,42)))
                    * smoothstep(0.41,0.75,valueNoise(q*9.0));
    float yarn = 0.5+0.5*cos(450.0*dot(q,normalize(POLE))+370.0*q.z);
    vec3 pores = vec3(valueNoise(q*92.0),valueNoise(q*92.0+5.3),grain)-0.5;
    vec3 normal = normalize(n + basis*(pores*(0.057+0.16*pits+0.24*scratches)
                            - tangent*gradient.x-side*gradient.y));
    vec3 hide = mix(vec3(0.12,0.001,0.003),vec3(0.64,0.017,0.006),clamp(0.53+scuff+0.22*pores.x,0.0,1.0));
    hide = mix(hide,vec3(0.62,0.22,0.065),0.42*scratches);
    hide *= (1.0-0.8*detail.z)*(1.0-0.38*pits)*(1.0-0.36*smoothstep(0.0,0.032,detail.x));
    vec3 albedo = mix(hide,vec3(0.91,0.73,0.47)*(0.44+0.29*yarn+pores.y*0.38),stitch);
    float foil = giltSprig(q)*smoothstep(-0.36,-0.03,scuff+pores.y*0.49);
    albedo = mix(albedo,vec3(0.78,0.38,0.052),foil);
    float ao = smoothstep(-0.84,0.15,n.y)*0.96+0.04;
    float gloss = clamp(0.226+scuff*0.17+0.1*pores.z+0.35*stitch+0.14*scratches,0.19,0.8);
    vec3 env = reflect(rd,normal);
    float rim = pow(1.0-clamp(dot(-rd,normal),0.0,1.0),3.0);
    float reflectedTree = 0.32+0.15*fbm(env.xz*4.0,4);
    vec3 reflection = mix(vec3(0.026,0.048,0.007),vec3(0.46,0.65,0.94),
                          smoothstep(reflectedTree-0.13,reflectedTree+0.22,env.y));
    reflection += vec3(1.65,1.4,1.02)*exp(-8.0*length(env-vec3(0.64,0.68,-0.36)));
    return ao*(albedo*(hemisphereLight(normal,skyFill,vec3(0.09,0.16,0.02)) +
                        light*wrapDiffuse(normal,sun,0.13)) +
               light*specularGGX(normal,-rd,sun,gloss,mix(vec3(0.042),vec3(0.88,0.51,0.13),foil)) +
               reflection*(foil*0.62+0.034+0.43*rim)*(1.0-0.92*stitch)*(1.0-0.77*detail.z));
}

vec3 scene(vec2 uv, vec2 lens) {
    vec2 probeXZ = meadowProbePos(iTime);
    vec3 probe = vec3(probeXZ.x,meadowHeight(probeXZ)+PROBE_RADIUS*0.968,probeXZ.y);
    vec3 ro = vec3(probe.x*0.675,1.01,probe.z-3.06);
    mat3 cam = cameraMatrix(ro,vec3(probe.x*0.675,probe.y-0.03,probe.z),0.0);
    vec3 rd = cameraRay(cam,uv,4.53);
    vec3 focus = ro + rd*((dot(probe-ro,cam[2])-0.27)/dot(rd,cam[2]));
    ro += cam*vec3(lens*0.028,0);
    rd = normalize(focus-ro);
    vec3 sun = normalize(vec3(sin(SUN_AZIMUTH),0.34,cos(SUN_AZIMUTH)));
    vec3 light = vec3(8.3,4.85,2.05);
    vec3 skyFill = vec3(0.34,0.52,0.84);
    float lodStart = max(LOD_BOUNDARY-2.4,0.5);
    float lodEnd = max(LOD_BOUNDARY+2.4,lodStart+1.0);
    float ground = traceMeadowGround(ro,rd,85.0);
    mat3 basis = ballFrame();
    float ball = ballHit(ro,rd,probe,basis);
    float limit = ground>0.0 ? ground : 85.0;
    if (ball>0.0) limit = min(limit,ball);
    Blade b = traceMeadowBlades(ro,rd,limit,iTime,lodStart,lodEnd,probe);
    vec3 col = vec3(0);
    vec3 contact = vec3(0);
    vec2 masks = vec2(0);
    float depth = b.depth;
    float lod = smoothstep(lodStart,lodEnd,depth);
    bool blade = depth < limit;
    if (!blade && limit == ball) {
        vec3 p = ro+rd*ball;
        vec3 n = normalize(p-probe);
        float visibility = 1.0;
        // Reuse the ribbon tracer for sunlight entering along the rows.
        // At grazing azimuths fade to the analytic canopy occlusion.
        if (sun.z>0.42 && n.y<0.7 && dot(n,sun)>-0.16) {
            Blade blocker = traceMeadowBlades(p,sun,1.75,iTime,lodStart,lodEnd,probe);
            if (blocker.depth<1.75) visibility -= 0.87*smoothstep(0.42,0.61,sun.z);
        }
        col = leather(n,rd,sun,light*visibility,skyFill,basis);
    } else if (ground>0.0 || blade) {
        if (ground<0.0) {
            col = meadowSky(rd,sun);
        } else if (!blade || lod>0.0) {
            vec3 pg = ro+rd*ground;
            vec3 ng = meadowNormal(pg.xz);
            contact = meadowContactField(pg.xz,iTime);
            vec4 pose = foliageCombineWindContact(meadowWind(pg.xz,iTime),0.0,contact.xy,contact.z);
            float footprint = ground/(0.5*4.53*iResolution.y*max(abs(dot(ng,rd)),0.06));
            vec2 field = pg.xz-pose.xy*0.52;
            float tuft = fbmLod(field*vec2(1.3,2.2),4,footprint*2.0);
            float fine = fbmLod(field*vec2(20,7),3,footprint*12.0);
            vec3 n = foliageCoverNormal(normalize(ng+vec3(fine,0,tuft)*0.53),pose.xy,contact.z,2.75*(1.0-smoothstep(10.0,16.0,ground)));
            float ao = foliageCoverAO(contact.z,0.45)*mix(0.011,0.78,lod);
            vec3 turf = mix(vec3(0.028,0.082,0.019),vec3(0.22,0.29,0.042),clamp(0.49+tuft+fine,0.0,1.0));
            col = turf*ao*(light*shadowBall(pg,probe,sun)*wrapDiffuse(n,sun,0.36)+hemisphereLight(n,skyFill,vec3(0.04)));
            masks.y = lod;
        }
        if (blade) {
            vec3 p = ro+depth*rd;
            float v = b.v;
            float head = b.seed*smoothstep(0.67,0.75,v);
            float shade = shadowBall(p,probe,sun);
            float ao = smoothstep(0.0,0.48,length(p-probe)-PROBE_RADIUS)*0.79+0.21;
            float canopy = smoothstep(0.01,0.43,p.y-meadowHeight(p.xz));
            float rib = exp(-abs(b.u)*13.0);
            float edge = pow(abs(b.u),6.0);
            vec3 leaf = mix(vec3(0.012,0.073,0.029),vec3(0.254,0.38,0.041),b.tint*b.tint);
            leaf = mix(leaf,vec3(0.35,0.193,0.036),smoothstep(0.84,0.997,b.age)*v*v);
            leaf *= (0.44+0.71*v+0.28*rib+0.41*edge+0.05*cos(19.0*b.u));
            leaf = mix(leaf,mix(vec3(0.12,0.064,0.009),vec3(0.65,0.42,0.11),b.floret)
                        *(0.35+0.76*b.tint),head);
            float trans = translucency(b.normal,-rd,sun,0.38,2.4,0.20);
            float direct = wrapDiffuse(b.normal,sun,0.48)+0.83*trans+0.21+head*0.12;
            vec3 fill = hemisphereLight(b.normal,skyFill,vec3(0.065,0.108,0.036));
            vec3 halfDir = (sun-rd)/max(length(sun-rd),1e-5);
            float glint = pow(max(dot(b.normal,halfDir),0.0),55.0);
            vec3 lit = ao*(leaf*(0.27+0.72*v)*fill + (leaf*direct+0.22*glint)*light*shade*
                           (0.026+canopy*canopy*(0.28+0.72*smoothstep(-0.18,0.19,gradientNoise(p.xz*3.8-p.y*sun.xz*7.0)))));
            col = mix(lit,col,lod);
            masks = vec2(1.0-lod,lod);
            contact = mix(b.contact,contact,lod);
        }
        // Filter distant gusts and terrain together as their projected
        // spacing falls below one pixel at grazing incidence.
        float haze = 1.0-exp(-0.11*max(depth-6.0,0.0));
        haze = mix(haze,1.0,smoothstep(13.0,28.0,depth));
        col = mix(col,meadowSky(rd,sun),haze);
    } else {
#if DEBUG_MODE == 3 || DEBUG_MODE == 5
        return vec3(0.04,0.05,0.07);
#else
        col = meadowSky(rd,sun);
#endif
    }
#if DEBUG_MODE == 3
    return vec3(masks,contact.z);
#elif DEBUG_MODE == 5
    return vec3(0.5+0.5*contact.xy/0.62,contact.z);
#else
    return tonemapAgX(col*1.20/(1.0+0.13*dot(uv,uv)));
#endif
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec3 col = vec3(0);
#if DEBUG_MODE == 0
    const int samples = 16;
#else
    const int samples = 4;
#endif
    // A fixed phase per pixel avoids animated sampling grain. Rotate
    // the aperture pattern independently of subpixel antialiasing.
    float angle = TAU*fract(52.982*fract(dot(floor(fragCoord),vec2(0.06711056,0.00583715))));
    for (int i=0;i<samples;++i) {
        float a = angle+2.39996323*float(i);
        vec2 lens = vec2(cos(a),sin(a))*sqrt((float(i)+0.5)/float(samples));
        vec2 shift = fract(vec2(0.754877,0.56984)*(float(i)+0.5))-0.5;
        col += scene((2.0*(fragCoord+shift)-iResolution.xy)/iResolution.y,lens)/float(samples);
    }
#if DEBUG_MODE == 0
    col = linearToSrgb(col)+ditherTPDF(fragCoord,iFrame);
#endif
    fragColor = vec4(col,1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
