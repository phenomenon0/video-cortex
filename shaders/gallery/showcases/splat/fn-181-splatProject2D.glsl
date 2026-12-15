#version 300 es
// bool splatProject2D(vec3 pWorld, mat3 cov3D, vec3 ro, mat3 cam, float focal, vec2 resolution, float nearZ, float nearFade, float minVarPx, float maxRadiusPx, out vec2 centerPx, out vec3 conic, out float radiusPx, out float viewDepth, out float opacityComp) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/splat/fn-181-splatProject2D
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


// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: common ----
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
// 4D integer hash, four decorrelated outputs (0 BigCrush failures in the JCGT study).
uvec4 pcg4d(uvec4 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    v ^= v >> 16u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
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
// Random vec4 in [0,1)^4 for an integer-valued 4D input.
vec4 hash44(vec4 p) { return uintToUnit(pcg4d(uvec4(ivec4(floor(p))))); }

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

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Focal length (the z of the view-space ray) for a vertical field of view in degrees.
float fovToFocal(float fovDegrees) { return 1.0 / tan(radians(fovDegrees) * 0.5); }

// ---- shader-skills library: splat ----
// Build a symmetric 3D covariance matrix aligned to `axis` with longitudinal std-dev `sigmaAlong` and transverse std-dev `sigmaAcross` (both in world units).
mat3 splatCov3D(vec3 axis, float sigmaAlong, float sigmaAcross) {
    float len2 = dot(axis, axis);
    vec3 u = (len2 > 1e-12) ? axis * inversesqrt(len2) : vec3(0.0, 1.0, 0.0);
    float s1 = max(sigmaAlong, 1e-6);
    float s2 = max(sigmaAcross, 1e-6);
    float v1 = s1 * s1;
    float v2 = s2 * s2;
    return v2 * mat3(1.0) + (v1 - v2) * outerProduct(u, u);
}
// Build a symmetric 3D covariance matrix from an orthonormal frame `basis` and per-axis std-devs `sigma`.
mat3 splatCov3D(mat3 basis, vec3 sigma) {
    vec3 s = max(sigma, vec3(1e-6));
    mat3 m = mat3(basis[0] * s.x, basis[1] * s.y, basis[2] * s.z);
    return m * transpose(m);
}
// Eigenvalues (lambdaMax, lambdaMin) of a symmetric 2x2 covariance stored as vec3(xx, xy, yy). Uses the sum-of-squares discriminant to avoid catastrophic cancellation when eigenvalues are close.
vec2 splatEigenvalues2D(vec3 cov2D) {
    float mid = 0.5 * (cov2D.x + cov2D.z);
    float halfDiff = 0.5 * (cov2D.x - cov2D.z);
    float rad = sqrt(max(halfDiff * halfDiff + cov2D.y * cov2D.y, 0.0));
    return vec2(mid + rad, mid - rad);
}
// Validate that a projected 2x2 covariance has finite entries, strictly positive eigenvalues, and major variance at most `maxVarPx` (guarding against near-plane giant-quad blowups).
bool splatValidCov2D(vec3 cov2D, float maxVarPx) {
    if (isnan(cov2D.x) || isnan(cov2D.y) || isnan(cov2D.z) ||
        isinf(cov2D.x) || isinf(cov2D.y) || isinf(cov2D.z)) {
        return false;
    }
    vec2 lam = splatEigenvalues2D(cov2D);
    return lam.x > 0.0 && lam.y > 0.0 && lam.x <= maxVarPx;
}
// Clamp a projected 2D covariance (in px^2) with an isotropic low-pass variance `minVarPx`, returning vec4(invCovXX, invCovXY, invCovYY, radius3SigmaPx) and the energy-preserving `opacityScale` = sqrt(det(raw) / det(clamped)). Returns vec4(0) and opacityScale = 0 on invalid input.
vec4 splatClampFootprint(vec3 cov2D, float minVarPx, float maxVarPx, out float opacityScale) {
    opacityScale = 0.0;
    if (!splatValidCov2D(cov2D, maxVarPx)) return vec4(0.0);
    vec2 lamRaw = splatEigenvalues2D(cov2D);
    float vMin = max(minVarPx, 1e-6);
    vec3 covF = cov2D + vec3(vMin, 0.0, vMin);
    vec2 lamF = splatEigenvalues2D(covF);
    if (lamF.x > maxVarPx || lamF.y <= 0.0) return vec4(0.0);
    float detRaw = max(lamRaw.x * lamRaw.y, 0.0);
    float detF = max(lamF.x * lamF.y, 1e-12);
    opacityScale = clamp(sqrt(detRaw / detF), 0.0, 1.0);
    vec3 conic = vec3(covF.z, -covF.y, covF.x) / detF;
    if (isnan(conic.x) || isnan(conic.y) || isnan(conic.z) ||
        isinf(conic.x) || isinf(conic.y) || isinf(conic.z)) {
        opacityScale = 0.0;
        return vec4(0.0);
    }
    return vec4(conic, 3.0 * sqrt(max(lamF.x, 0.0)));
}
// Project a world-space 3D Gaussian (pWorld, cov3D) into screen-pixel EWA ellipse parameters. `cam` is cameraMatrix(ro, ta, roll); `focal` is fovToFocal(fovDeg); `resolution` is iResolution.xy. Rejects splats crossing or behind `nearZ` BEFORE Jacobian evaluation, fades smoothly across `nearFade`, clamps peripheral Jacobian slopes, validates finite positive eigenvalues, and compensates opacity. Outputs `centerPx` (relative to screen center), `conic` (inv cov2D), `radiusPx`, `viewDepth`, `opacityComp`.
bool splatProject2D(
    vec3 pWorld, mat3 cov3D, vec3 ro, mat3 cam, float focal, vec2 resolution,
    float nearZ, float nearFade, float minVarPx, float maxRadiusPx,
    out vec2 centerPx, out vec3 conic, out float radiusPx, out float viewDepth, out float opacityComp
) {
    centerPx = vec2(0.0);
    conic = vec3(0.0);
    radiusPx = 0.0;
    opacityComp = 0.0;

    vec3 t = transpose(cam) * (pWorld - ro);
    viewDepth = t.z;
    if (isnan(t.x) || isnan(t.y) || isnan(t.z) || isinf(t.x) || isinf(t.y) || isinf(t.z)) {
        return false;
    }
    float nz = max(nearZ, 1e-4);
    if (t.z <= nz) return false;

    mat3 covView = transpose(cam) * cov3D * cam;
    float sigmaZ = sqrt(max(covView[2][2], 0.0));
    float fadeSpan = max(nearFade, 1.25 * sigmaZ);
    float nearAlpha = (fadeSpan > 1e-5) ? smoothstep(nz, nz + fadeSpan, t.z) : 1.0;
    if (nearAlpha <= 1e-4) return false;

    float f = max(focal, 1e-4);
    float aspect = resolution.x / max(resolution.y, 1.0);
    float limY = 1.35 / f;
    float limX = limY * aspect;
    float invZ = 1.0 / t.z;
    float tx = clamp(t.x * invZ, -limX, limX) * t.z;
    float ty = clamp(t.y * invZ, -limY, limY) * t.z;

    float fPx = 0.5 * f * resolution.y;
    centerPx = fPx * t.xy * invZ;

    float invZ2 = invZ * invZ;
    vec3 J0 = vec3(fPx * invZ, 0.0, -fPx * tx * invZ2);
    vec3 J1 = vec3(0.0, fPx * invZ, -fPx * ty * invZ2);
    vec3 cov2D = vec3(dot(J0, covView * J0), dot(J0, covView * J1), dot(J1, covView * J1));

    float maxVarPx = (maxRadiusPx / 3.0) * (maxRadiusPx / 3.0);
    float comp = 0.0;
    vec4 clamped = splatClampFootprint(cov2D, minVarPx, maxVarPx, comp);
    if (comp <= 0.0 || clamped.w <= 0.0) return false;

    if (abs(centerPx.x) > 0.5 * resolution.x + clamped.w ||
        abs(centerPx.y) > 0.5 * resolution.y + clamped.w) {
        return false;
    }

    conic = clamped.xyz;
    radiusPx = clamped.w;
    opacityComp = comp * nearAlpha;
    return opacityComp > 1e-4;
}
// Evaluate the 2D elliptical Gaussian weight at `pixelOffsetPx = fragPx - centerPx` for `conic` = inv(cov2D). Smoothly tapers to 0 at 3 sigma (Mahalanobis^2 = 9) to avoid hard bounding-ellipse rings.
float splatEval2D(vec2 pixelOffsetPx, vec3 conic) {
    float q = conic.x * pixelOffsetPx.x * pixelOffsetPx.x
            + 2.0 * conic.y * pixelOffsetPx.x * pixelOffsetPx.y
            + conic.z * pixelOffsetPx.y * pixelOffsetPx.y;
    if (q < 0.0 || q >= 9.0) return 0.0;
    return exp(-0.5 * q) * (1.0 - smoothstep(6.25, 9.0, q));
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Carbon stars • blue hour on the quay
// @render time=1.2
const float shutter=.022; // one sigma in flight units
const float aperture=.011;
const vec2 tip=vec2(-.284,-.058);
const vec2 stem=vec2(.8660254,.5);
const vec3 eye=vec3(0.,0.,3.);
const vec3 flame=vec3(1.,.285,.043);
const float cycle=6.283185307;
float sqC(float x){return x*x;}

vec3 quay(vec2 uv){
    float horizon=uv.y+.195*uv.x+.55;
    vec3 sky=vec3(.006,.03,.046)*exp(-.8*sqC(horizon-.75))*
        max(.07,.49+.72*fbm(uv*1.7,4));
    sky*=.08+smoothstep(-.35,.42,horizon-.52*valueNoise(vec2(uv.x*4.,6.)));
    for(int i=0;i<68;i++){
        vec4 h=hash44(vec4(i,3,7,5));
        float x=4.*h.x-2.;
        float y=.5*sqC(h.y)+.1*sin(5.*x);
        float r=.038+.135*sqC(h.z);
        vec2 offset=vec2(uv.x-x,horizon-y);
        float d=length(offset*vec2(1.+.18*x*x,1.))/r;
        vec3 tint=mix(vec3(.09,.55,.68),vec3(1.,.42,.12),step(.58,h.w));
        sky+=tint*pow(h.w+.18,4.)*(.046+.21*h.z)*
          ((1.-smoothstep(.87,1.09,d))*(.68+.29*d)+.08*exp(-d*d*.32));
    }
    return sky;
}

// Two drifting, looped parcels of backlit smoke
float plume(vec2 q,float t){
    float density=0.;
    for(int j=0;j<2;j++){
        float u=fract(t+.5*float(j));
        vec2 p=q-vec2(.73,1.13)*u;
        p.x-=.56*p.y+.13*sin(6.*p.y+float(j));
        vec2 w=vec2(fbm(3.8*p,4),fbm(4.*p+8.,4));
        float field=fbm(6.*p+1.32*w,5);
        density+=sqC(sin(3.141593*u))*exp(-sqC((p.x+w.x*.38)/(.17+.25*u)))*
            exp(-sqC((p.y+.18)/.68))*smoothstep(-.16,.39,field);
    }
    return density*smoothstep(-.17,.09,q.y);
}

float ash(vec3 p){
    float grain=valueNoise(p*39.)*.56+valueNoise(p*91.)*.3+valueNoise(p*185.)*.14;
    return length(vec3(max(p.x,0.),p.yz))-.065-.034*(grain-.5);
}

vec3 coating(vec2 local,float pulse,out float front,out float mask){
    mask=0.; front=3.;
    if(abs(local.y)>.086 || local.x>.09) return vec3(0.);
    vec3 p=vec3(local,.09);
    float d=.1;
    for(int j=0;j<36;j++){
        d=ash(p);
        if(d<.00045 || p.z<-.04) break;
        p.z-=max(.0006,.51*d);
    }
    if(d>.002) return vec3(0.);
    mask=1.-smoothstep(.00045,.002,d);
    front-=p.z;
    vec2 e=vec2(.0017,0.);
    vec3 n=normalize(vec3(ash(p+e.xyy)-ash(p-e.xyy),ash(p+e.yxy)-ash(p-e.yxy),
                           ash(p+e.yyx)-ash(p-e.yyx)) + vec3(0.,0.,.00001));
    vec3 l=normalize(vec3(1.,.35,.33));
    float ao=smoothstep(.047,.078,length(p.yz));
    float vis=1.;
    for(int i=1;i<7;i++){
        float s=float(i)*.007;
        vis=min(vis,clamp(.27+ash(p+l*s)*3./s,0.,1.));
    }
    float mica=valueNoise(p*168.);
    float facing=max(0.,dot(n,l));
    float glint=pow(max(dot(n,normalize(l+vec3(0.,0.,1.))),0.),19.);
    float lit=pulse/(.026+p.x*p.x);
    vec3 surface=vec3(.043,.091,.15)*(.15+.85*ao)*max(.13,dot(n,normalize(vec3(0.,1.,.4))));
    surface+=flame*lit*(vis*(.084*facing+glint*.9)+.016*ao);
    surface*=.16+1.2*mica*mica;
    float fissure=smoothstep(.52,.77,valueNoise(p*68.)+.18*(1.-ao));
    return surface+vec3(1.,.085,.003)*fissure*exp(19.*p.x)*18.*pulse;
}

// Project the exposure ellipsoid. Defocus spreads the flux in both axes.
vec3 ember(vec2 pixel,vec3 p,vec3 v,float power,float width,float front,float mask){
    float blur=aperture*abs(p.z);
    float along=max(.001,length(v)*shutter);
    vec2 sigma=sqrt(vec2(along*along,width*width)+blur*blur);
    mat3 cov=splatCov3D(v,sigma.x,sigma.y);
    vec2 c; vec3 k; float r,z,op;
    if(!splatProject2D(p,cov,eye,cameraMatrix(eye,vec3(0.),0.),fovToFocal(36.869898),
                     iResolution.xy,.18,.18,.235,1.5*iResolution.y,c,k,r,z,op)) return vec3(0.);
    // Quench the outer spray smoothly before the edge of the macro field.
    vec2 extent=abs(c)*2./iResolution.xy;
    op*=1.-smoothstep(.71,.944,max(extent.x,extent.y));
    vec2 d=pixel-c;
    if(dot(d,d)>9.*r*r) return vec3(0.);
    op*=1.-mask*smoothstep(front-.01,front+.01,z);
    float core=splatEval2D(d,k);
    float scatter=splatEval2D(d,k/9.)*.024;
    return (core+scatter)*power*op*along*width/(sigma.x*sigma.y)*flame;
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 pixel=fragCoord-.5*iResolution.xy;
    vec2 uv=2.*pixel/iResolution.y;
    vec2 q=uv-tip;
    float t=fract(iTime/3.), a=cycle*t;
    float pulse=1.+.17*sin(11.*a)+.14*cos(17.*a)+.15*sin(5.*a);
    float r=length(q);
    vec3 col=quay(uv);
    float fog=plume(q,t);
    col+=fog*(vec3(.025,.056,.082)+vec3(1.,.55,.26)*pulse*.033/(.09+r*r));
    float front,mask;
    vec3 rod=coating(vec2(dot(q,stem),dot(q,vec2(-stem.y,stem.x))),pulse,front,mask);
    col=mix(col,rod,mask);

    // Individual grains leave the cap at staggered phases and cool under drag.
    for(int i=0;i<240;i++){
        vec4 h=hash44(vec4(i,32,3,5));
        vec3 seed=hash33(vec3(i,2,19));
        float u=fract((2.+floor(3.*seed.x))*t+h.w);
        float phi=cycle*h.x;
        vec3 v=vec3(cos(phi),sin(phi),2.*h.z-1.)*(.35+1.52*h.y);
        if(dot(v.xy,stem)<0.) v.z+=sign(v.z)*.42;
        vec3 p=vec3(tip,0.)+v*u*(1.-.19*u);
        p.y-=.26*u*u;
        v*=1.-.38*u;
        v.y-=.52*u;
        float power=(1.+25.*sqC(seed.y))*smoothstep(0.,.035,u)*(1.-smoothstep(.16,.94,u));
        col+=ember(pixel,p,v,power,.00052+.00062*seed.z,front,mask);
    }
    // The brighter grains fracture in flight. Children inherit some momentum.
    for(int i=0;i<16;i++){
        vec4 h=hash44(vec4(i,62,74,3));
        float u=fract((1.+mod(float(i),3.))*t+h.w);
        float phi=cycle*h.x;
        vec3 v=vec3(1.65*cos(phi)+.54,1.23*sin(phi)+.26,.48*(h.z-.5));
        float split=.26+.22*h.y;
        float dt=u-split;
        vec3 origin=vec3(tip,0.)+v*min(split,u);
        col+=ember(pixel,origin,v,31.*smoothstep(0.,.06,u)*(1.-smoothstep(-.03,.02,dt)),.0011,front,mask);
        if(dt<=0. || dt>.44) continue;
        for(int j=0;j<14;j++){
            vec3 b=hash33(vec3(i,j,13));
            vec3 w=vec3(cos(cycle*b.x),sin(cycle*b.x),b.z-.5)*(.22+.52*b.y)+v*.14;
            vec3 p=origin+w*dt;
            p.y-=.36*dt*dt;
            w.y-=.72*dt;
            float power=22.*smoothstep(0.,.03,dt)*(1.-smoothstep(.08,.44,dt));
            col+=ember(pixel,p,w,power,.00068,front,mask);
        }
    }
    // Bright metal flecks at the moving combustion front
    for(int i=0;i<55;i++){
        vec3 h=hash33(vec3(i,8,37));
        float u=fract(6.*t+h.x);
        vec3 v=vec3(cos(cycle*h.y),sin(cycle*h.y),h.z-.5);
        vec3 p=vec3(tip,.042)+v*(.038+u*.175);
        col+=ember(pixel,p,v,36.*sqC(sin(3.141593*u)),.00066,front,mask);
    }
    vec2 hot=q+.015*vec2(sin(a*7.),cos(a*5.));
    hot+=.032*vec2(fbm(hot*21.+vec2(sin(a),cos(a)),3),fbm(hot*35.-vec2(cos(a),sin(a)),3));
    float core=length(hot*vec2(.89,1.22));
    col+=pulse*(flame*.013/(.007+r*r)+vec3(1.,.58,.19)*21.*exp(-sqC(core/.054)));
    col*=exp(-.31*dot(uv,uv));
    fragColor=vec4(linearToSrgb(1.-exp(-col))+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
