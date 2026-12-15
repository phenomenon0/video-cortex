#version 300 es
// Seed Head Splats | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/examples/example-seed-head-splats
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
// Milkweed seed head rendered with depth-sorted anisotropic 3D Gaussian splats vs supersampled curve segments.
// @render time=0.0
// @variant DEBUG_MODE=1
// @variant DEBUG_MODE=4
// @variant DEBUG_MODE=5
// @variant DEBUG_MODE=6
// @variant RENDER_MODE=1
#define DEBUG_MODE 0   // 1 2D ellipse contours, 2 tangents/normals, 3 filament IDs, 4 hit cost & near-plane fade, 5 integrated alpha & silhouette, 6 split splats vs curves
#define RENDER_MODE 0  // 0 real-time depth-sorted Gaussian splats, 1 supersampled curve reference
#define REF_SAMPLES 16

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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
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

// ---- shader-skills library: sdf3d ----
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
// Focal length (the z of the view-space ray) for a vertical field of view in degrees.
float fovToFocal(float fovDegrees) { return 1.0 / tan(radians(fovDegrees) * 0.5); }
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
}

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
// Accumulate one front-to-back alpha-blended splat contribution into radiance and transmittance.
void splatFrontToBackStep(inout vec3 accumCol, inout float transmittance, vec3 radiance, float alpha) {
    float a = clamp(alpha, 0.0, 1.0);
    accumCol += transmittance * a * radiance;
    transmittance *= (1.0 - a);
}

// ---- shader-skills library: shading ----
// Schlick Fresnel. u is VoH for lights and NoV for environment reflections and rims. f0 = 0.04 for dielectrics (plastic, skin, stone, water ~0.02); for metals f0 = base color.
vec3 fresnelSchlick(float u, vec3 f0) {
    float m = clamp(1.0 - u, 0.0, 1.0);
    float m2 = m * m;
    return f0 + (1.0 - f0) * (m2 * m2 * m);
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
const float CAMERA_TILT = 0.22;   // elevation radians: 0.22 hero, 1.55 end-on through tuft
const float CAMERA_DIST = 2.55;   // distance from seed crown: < 1.1 crosses near plane
const float LIGHT_ANGLE = 0.72;   // key light azimuth offset
const float MIN_FOOTPRINT = 0.42; // minimum screen sigma (px) with opacity compensation
const float EXPOSURE = 1.18;

const int NUM_FILAMENTS = 268;
const int SPLATS_PER_FILAMENT = 32;
const int MAX_SPLAT_HITS = 28;
const int MAX_REF_HITS = 6;

const float NEAR_Z = 0.14;
const float NEAR_FADE = 0.08;
const float FOV_DEG = 32.5;
const vec3 CROWN_POS = vec3(0.0, -0.04, 0.0);

// Flattened mahogany teardrop achene with papery wing margin and sculpted apical coma collar.
float seedSDF(vec3 p, out float wingMask, out float collarMask, out float pitMask) {
    vec3 q = p - vec3(0.0, -0.33, 0.0);
    float u = clamp((q.y + 0.28) / 0.56, 0.0, 1.0);
    q.x -= 0.012 * sin(u * 4.2) * (1.0-u);
    // Vary the cross section only once. A second taper pinches the basal pole.
    float width = 0.214 * (1.0 - 0.82 * u * u);
    float wave = gradientNoise(q.xy * vec2(28.0,42.0));
    float fold = sin(45.0*q.y + 14.0*q.x) + 0.55*sin(87.0*q.y-34.0*q.x);
    q.z -= 0.32*q.x*q.x + (0.011*fold + 0.009*wave)*smoothstep(0.06,0.13,abs(q.x));
    vec3 sc = vec3(width * 0.68, 0.253, 0.084 - 0.045*u);
    vec3 heart = q - vec3(0.0,0.006,0.0);
    // A shallow raphe seam follows the curved centre of the kernel.
    float seam = (q.x-0.009*sin(u*6.4)-0.019*(u-0.5))/0.011;
    heart.z += sign(q.z)*0.006*exp(-seam*seam)*sin(PI*u);
    float dCore = (length(heart / sc) - 1.0) * sc.z;
    float rho = length(q.xy / vec2(width,0.28)) + 0.032*wave + 0.014*fold;
    float lip = exp(-abs(rho-0.975)*68.0);
    float wingHalf = 0.009 - 0.006*smoothstep(0.65,0.97,rho) + 0.005*lip;
    float dWing = max((rho - 1.0)*width*0.73, abs(q.z)-wingHalf);
    float d = smin(dWing, dCore, 0.009);

    // Sculpted apical coma collar rim and recessed organic socket cup at CROWN_POS.
    vec3 qc = p - CROWN_POS;
    float rCollar = length(qc.xz);
    float dCollar = length(vec2(rCollar - 0.018, qc.y + 0.005 + 0.002*sin(qc.x*297.0))) - 0.0086;
    float dNeck = sdRoundCone(p - vec3(0.0, -0.085, 0.0), 0.021, 0.0165, 0.038);
    float dCollarTotal = smin(dCollar, dNeck, 0.008);
    d = smin(dCollarTotal, d, 0.012);

    // Cleanly cap the seed apex at the collar rim and carve a recessed socket pit.
    d = smax(d, qc.y - 0.003, 0.004);
    float dPit = length(qc - vec3(0.0, 0.004, 0.0)) - 0.017;
    d = smoothSubtract(d, dPit, 0.004);

    // Longitudinal pericarp ribs and fine corky cellular micro-relief on the core.
    float coreMask = 1.0 - smoothstep(-0.01, 0.03, dCore - dWing);
    float ribs = sin(q.x / width * 32.0 + fbm(vec2(q.x * 18.0, q.y * 6.0), 2) * 3.8) * 0.00054;
    float micro = fbm(vec2(p.x * 38.0 + p.z * 26.0, p.y * 14.0), 3) * 0.0016;
    float reliefEnv = smoothstep(0.05, 0.25, u) * (1.0 - smoothstep(0.75, 0.96, u));
    d += (ribs + micro) * reliefEnv * (0.45 + 0.55 * coreMask);

    wingMask = 1.0 - smoothstep(-0.006, 0.012, dWing - dCore);
    collarMask = 1.0 - smoothstep(-0.005, 0.012, dCollar - dCore);
    pitMask = 1.0 - smoothstep(-0.003, 0.010, dPit);
    return d;
}

float seedSDFOnly(vec3 p) {
    float wm, cm, pm;
    return seedSDF(p, wm, cm, pm);
}

vec3 seedNormal(vec3 p) {
    vec2 e = vec2(0.0015, -0.0015);
    return normalize(
        e.xyy * seedSDFOnly(p + e.xyy) +
        e.yyx * seedSDFOnly(p + e.yyx) +
        e.yxy * seedSDFOnly(p + e.yxy) +
        e.xxx * seedSDFOnly(p + e.xxx)
    );
}

float seedShadow(vec3 p, vec3 L) {
    vec2 bound = iSphere(p, L, vec3(0.0, -0.33, 0.0), 0.34);
    if (bound.y < 0.0) return 1.0;
    float t = max(0.015, bound.x);
    float tEnd = min(bound.y, 1.2);
    float res = 1.0;
    for (int i = 0; i < 6; i++) {
        float d = seedSDFOnly(p + L * t);
        if (d < 0.001) return 0.05;
        res = min(res, 10.0 * d / t);
        t += clamp(d, 0.02, 0.16);
        if (t > tEnd) break;
    }
    return clamp(res, 0.05, 1.0);
}

// Shared strand control points (golden-angle phyllotaxis) used by BOTH splats and supersampled curves.
void evalFilamentControlPoints(int id, float time, out vec3 p0, out vec3 p1, out vec3 p2, out float rRoot) {
    float fid = float(id);
    vec3 rnd = hash32(vec2(fid, 11.0));
    vec3 rnd2 = hash32(vec2(fid, 37.0));

    // Tufts grow in uneven locks. Neighbours share a growth axis, then
    // separate as the gust reaches the soft ends.
    float group = floor(fid/4.0);
    vec3 lock = hash32(vec2(group,5.7));
    float frac = (4.0*group+1.0)/float(NUM_FILAMENTS);
    float az = group*2.39996323 + 0.36*(lock.z-0.5) + (rnd.x-0.5)*0.18;
    float polar = mix(0.02,0.86,pow(frac,0.73)) + 0.26*(lock.y-0.5) + (rnd.y-0.5)*0.12;
    vec3 dir = vec3(sin(polar)*cos(az),cos(polar),sin(polar)*sin(az));

    float rootR = mix(0.0020, 0.0148, sqrt(frac));
    p0 = CROWN_POS + vec3(cos(az) * rootR, -0.003 - 0.0015 * frac, sin(az) * rootR);

    float len = (1.08 + 0.138*sin(frac*PI))*(0.74+0.27*lock.x+0.21*(rnd.z-0.5));
    float gust = 1.68*time - 1.1*frac + 0.25*lock.y;
    float bend = 0.10*sin(gust)+0.035*sin(time*2.73-0.65);
    vec3 across = vec3(-sin(az),0.0,cos(az));
    vec3 rise = normalize(mix(vec3(0,1,0),dir,0.29+0.47*lock.y));
    p1 = p0 + len*(rise*0.58 + across*0.28*(lock.z-0.5));
    p1.x += 0.038*sin(gust+0.65);
    // Swing the axis about the attachment rather than stretching its length.
    float angle = 0.105+0.68*bend + 0.025*sin(2.65*time+fid);
    dir.xy = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*dir.xy;
    p2 = p0 + len*(dir + across*(0.44*(lock.x-0.5)+0.17*(rnd2.x-0.5)));
    p2.y -= len*(0.01 + 0.082*frac*frac + 0.055*rnd2.z);
    p2.z += 0.046*sin(gust*0.8+az);
    // Wind combs the free ends into the slipstream. Limit transverse
    // excursion progressively, keeping each tip mobile under load.
    p2.x = 0.625*tanh(p2.x/0.79);
    p1.x *= 0.81;
    rRoot = 0.0011*(0.39+1.22*rnd2.z);
}

vec3 evalFilamentPoint(vec3 p0, vec3 p1, vec3 p2, float rRoot, float s, out vec3 tangent, out float rad) {
    float om = 1.0 - s;
    vec3 pos = om*om*p0 + 2.0*om*s*p1 + s*s*p2;
    vec3 dpos = 2.0*om*(p1-p0) + 2.0*s*(p2-p1);
    // Stable root frame even when a tip swings directly over its socket.
    vec3 axis = normalize(vec3(p0.z,0.0,-p0.x));
    vec3 side = cross(axis,normalize(p1-p0));
    float phase = 6700.0*rRoot + 285.0*p0.z;
    float freq = 12.0+5.0*sin(phase);
    float a = freq*s+phase+0.69*sin(2.1*iTime+phase-3.2*s);
    float da = freq-2.208*cos(2.1*iTime+phase-3.2*s);
    float b = 1.77*freq*s+2.1*phase-1.5*iTime;
    float curl = 0.018+0.013*sin(phase*3.85);
    float stray = smoothstep(0.40,0.93,sin(phase*2.21));
    float arc = PI*s;
    vec3 loop = 0.066*stray*(side*cos(phase) + axis*sin(phase));
    pos += loop*sin(arc);
    dpos += PI*loop*cos(arc);
    vec3 wave = curl*(axis*sin(a)+0.64*side*cos(a)) + 0.005*side*sin(b);
    vec3 slope = curl*da*(axis*cos(a)-0.64*side*sin(a)) + 0.00885*freq*side*cos(b);
    pos += s*s*wave;
    dpos += 2.0*s*wave+s*s*slope;
    tangent = normalize(dpos + vec3(1e-6));
    float taper = pow(clamp(s, 0.0, 1.0), 0.72);
    rad = rRoot * mix(1.0, 0.39, taper);
    return pos;
}

float filamentTipFade(float s) {
    return 1.0 - 0.81 * smoothstep(0.88, 1.0, s);
}

// Compute world center, covariance, and radius for filament segment k (shared by renderer & diagnostics).
mat3 evalFilamentSplat(
    int k, vec3 pPrev, vec3 pCur, vec3 tPrev, vec3 tCur, float rPrev, float rCur,
    out vec3 mu, out vec3 tMid, out float rMid, out float segLen
) {
    vec3 seg = pCur - pPrev;
    segLen = length(seg);
    vec3 axis = seg / max(segLen, 1e-6);
    tMid = normalize(tPrev + tCur);
    rMid = 0.5 * (rPrev + rCur);
    // Seat the root splat slightly forward in the crown socket so its longitudinal tail does not bleed down the collar.
    float anchor = (k == 0) ? 0.62 : 0.50;
    float sAlong = ((k == 0) ? 0.40 : 0.55) * segLen;
    mu = mix(pPrev, pCur, anchor);
    return splatCov3D(axis, sAlong, 0.64 * rMid);
}

vec3 lightKeyDir() {
    float a = LIGHT_ANGLE;
    return normalize(vec3(cos(a) * 0.85, 0.55, sin(a) * 0.85));
}

vec3 lightRimDir() {
    float a = LIGHT_ANGLE + 4.40;
    return normalize(vec3(cos(a) * 0.90, 0.20, sin(a) * 0.90));
}

vec3 shadeSeed(vec3 p, vec3 N, vec3 V, float wingMask, float collarMask, float pitMask, vec3 keyDir, vec3 rimDir) {
    float u = clamp((p.y+0.61)/0.56,0.0,1.0);
    vec2 grain = vec2((p.x-0.012*sin(u*4.2)*(1.0-u))/(1.0-0.82*u*u),p.y);
    float grainFine = fbm(grain*vec2(38.0,29.0),3);
    float rho = length(vec2(grain.x/0.214,(p.y+0.33)/0.28));
    // The testa grows from cellular plates. Curl the normal across the same
    // walls that accumulate the darker pigment, leaving a small waxy centre.
    vec2 lattice = grain*vec2(73.0,46.0) + grainFine*0.85;
    vec4 cell = voronoi(lattice,0.95);
    vec2 radial = lattice-cell.zw-0.95*hash22(cell.zw);
    float wall = 1.0-smoothstep(0.015,0.22,cell.y-cell.x);
    float fleck = hash12(cell.zw);
    float rim = smoothstep(0.93,0.995,rho);
    float theta = atan(p.y+0.33,abs(grain.x)+1e-6);
    float vein = fbm(vec2(15.0*rho+27.0*cos(theta), 40.0*sin(theta)+6.0*rho),3);
    float ray = pow(0.5+0.5*cos(theta*93.0+4.2*vein),4.0);
    float crackle = fbm(grain*vec2(121.0,63.0),2);
    float dry = smoothstep(0.25,0.64,crackle+0.57*grainFine+0.32*wall);
    vec3 coreCol = mix(vec3(0.023,0.004,0.002),vec3(0.156,0.043,0.015),
        clamp(0.14 + 0.76*grainFine + 0.42*fleck - 0.25*wall,0.0,1.0));
    coreCol *= 0.96+0.34*crackle;
    coreCol += vec3(0.066,0.031,0.014)*dry;
    vec3 wingCol = vec3(0.52,0.19,0.047)*(0.38+0.67*vein + 1.18*rim + 0.40*ray);
    vec3 collarCol = mix(vec3(0.27,0.113,0.032), vec3(0.059,0.018,0.006),pitMask);
    vec3 albedo = mix(mix(coreCol,wingCol,wingMask),collarCol,collarMask);
    float cavityAO = (1.0-0.83*pitMask)*(1.0-0.55*exp(-abs(rho-0.74)*27.0));
    float rough = mix(0.163*dry+0.275+0.17*wall+0.09*fleck,0.64,wingMask);
    N = normalize(N + 0.26*(1.0-wingMask)*vec3(radial*(0.38+wall),0.0));

    vec3 fillDir = normalize(vec3(-0.72, 0.30, 0.52));
    vec3 col = vec3(0.0);
    for (int i = 0; i < 3; i++) {
        vec3 L = (i == 0) ? keyDir : ((i == 1) ? fillDir : rimDir);
        vec3 lc = (i == 0) ? vec3(1.00, 0.94, 0.84) * 2.85
                : ((i == 1) ? vec3(0.45, 0.68, 0.91) * 0.82
                            : vec3(1.00, 0.48, 0.13) * 5.25);
        float nl = max(dot(N, L), 0.0);
        vec3 H = normalize(L + V + vec3(1e-7));
        float nh = max(dot(N, H), 0.0);
        float nv = max(dot(N, V), 0.02);
        vec3 F = fresnelSchlick(max(dot(H, V), 0.0), vec3(0.035));
        float a2 = rough * rough * rough * rough;
        float denom = nh * nh * (a2 - 1.0) + 1.0;
        float D = a2 / max(PI * denom * denom, 1e-5);
        float spec = F.r * D / max(4.0 * nl * nv + 0.14, 0.14) * nl;
        // Thin papery wing margin transmits warm amber glow under backlit angles.
        float backTrans = pow(max(dot(-V, L), 0.0), 2.4) * (1.0 - 0.5 * nl);
        float trans = wingMask * backTrans * (0.36+rim*0.34);
        // The thin membrane transmits the rim. Start the back ray beyond
        // its far face so the adjacent thick kernel can still cast a shadow.
        float offset = (i == 2 && wingMask > 0.5) ? -0.012 : 0.002;
        float shadow = seedShadow(p+N*offset,L);
        // Shadow of the root bundle where the silk seats inside the lip.
        vec3 socket = p-CROWN_POS;
        float occlusion = length(socket.xz-L.xz*socket.y/max(L.y,0.1));
        shadow *= mix(1.0,smoothstep(0.006,0.035,occlusion),collarMask);
        lc *= mix(0.16,1.0,shadow);
        col += (albedo * (nl / PI) * cavityAO + vec3(spec) * cavityAO + wingCol * trans) * lc;
    }
    // Grazing sky reflection on the waxy shell and a thin backlit margin.
    vec3 refl = reflect(-V,N);
    float sky = smoothstep(0.18,0.8,-refl.x+0.33*refl.y);
    vec3 coat = fresnelSchlick(max(dot(N,V),0.0),vec3(0.036));
    col += (1.0-wingMask)*cavityAO*coat*sky*vec3(0.22,0.35,0.43);
    col += wingCol*wingMask*rim*max(dot(N,rimDir),0.0);
    return col;
}

float gaussLobe(float x, float b) {
    return exp(-0.5 * x * x / (b * b)) / (b * 2.5066283);
}

vec3 shadeFilamentLobe(vec3 T, vec3 V, vec3 L, vec3 lCol, float sh) {
    float sI = clamp(dot(L, T), -1.0, 1.0);
    float sR = clamp(dot(V, T), -1.0, 1.0);
    float th = 0.5 * (asin(sI) + asin(sR));
    float td = 0.5 * (asin(sI) - asin(sR));

    vec3 Lp = L - T * sI;
    vec3 Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-8)), -1.0, 1.0);
    float chalf = sqrt(max(0.5 + 0.5 * cphi, 0.0));
    float shalf = sqrt(max(0.5 - 0.5 * cphi, 0.0));
    float cd = max(cos(td), 0.28);
    float cI = sqrt(max(1.0 - sI * sI, 0.0));
    float norm = cI / (cd * cd);

    float F = 0.045 + 0.955 * pow(clamp(1.0 - cd * chalf, 0.0, 1.0), 5.0);
    float beta = 0.088;
    vec3 tint = vec3(0.98, 0.94, 0.87);
    vec3 transTint = vec3(1.00, 0.92, 0.78);

    vec3 R = vec3(F * 0.22 * chalf * gaussLobe(th, beta)) * norm;
    // Hollow-cellulose forward-scattering (TT) concentrates luminous ivory-gold energy when backlit.
    float forwardView = pow(max(dot(-V, L) * 0.5 + 0.5, 0.0), 1.8);
    float nTT = exp(-4.8 * chalf * chalf) * 0.45 + pow(shalf, 5.0) * 0.85 + pow(shalf, 12.0) * 1.65;
    vec3 TT = (1.0 - F) * (1.0 - F) * transTint * (0.52 + 0.58 * forwardView) * nTT * gaussLobe(th, 0.80 * beta + 0.035) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * tint * tint * 0.10 * (0.4 + 0.6 * chalf) * gaussLobe(th, 1.8 * beta) * norm;
    vec3 diff = tint * 0.095 * cI * (0.48 + 0.52 * sh);

    return ((R + TRT) * sh + TT * mix(0.24, 1.0, sh) + diff) * lCol;
}

vec3 shadeFilament(vec3 p, vec3 T, vec3 V, float sParam, vec3 keyDir, vec3 rimDir) {
    float crownAO = mix(0.10, 1.0, smoothstep(0.0, 0.32, sParam));
    float shKey = seedShadow(p, keyDir) * crownAO;
    float shRim = seedShadow(p, rimDir) * mix(0.085, 1.0, smoothstep(0.0, 0.27, sParam));
    vec3 fillDir = normalize(vec3(-0.72, 0.30, 0.52));
    // Optical depth rises inside the bundle and falls quickly past its waist.
    float density = exp(-7.8*sParam) * (1.0+0.65*dot(T,keyDir));
    // A transmission highlight runs across the fibres as their normals
    // turn. The downwind bundle gets less direct sky than the outer locks.
    float depth = dot(p-CROWN_POS,rimDir);
    float light = exp(-1.83*density)*mix(0.32,1.27,smoothstep(-0.5,0.1,depth));
    // A narrow strip of reflected open sky below the warm rim.
    vec3 sky = normalize(vec3(0.71,-0.36,-0.69));
    float silk = gaussLobe(dot(T,normalize(sky+V+vec3(1e-6))),0.079);
    vec3 glint = vec3(0.073,0.19,0.31)*silk*smoothstep(0.18,0.69,sParam);
    vec3 base = mix(vec3(0.043,0.018,0.004),vec3(0.17,0.091,0.038),
                    0.5+0.5*sin(p.x*680.0+174.0*p.z));
    return base*exp(-16.0*sParam) + light * (glint+shadeFilamentLobe(T, V, keyDir, vec3(0.49, 0.74, 1.00) * 1.95, shKey)
         + shadeFilamentLobe(T, V, fillDir, vec3(0.29, 0.60, 1.0) * 0.92, crownAO)
         + shadeFilamentLobe(T, V, rimDir, vec3(1.00, 0.64, 0.29) * 1.42, shRim));
}

vec3 backgroundColor(vec2 uv) {
    // Late sun grazes the windward side of the meadow. Track the seed as
    // it moves across successively closer planes of bent seed grass.
    vec2 sun = uv-vec2(1.75,1.18);
    float shaft = exp(-1.22*dot(sun,sun));
    vec2 track = vec2(0.057,-0.037)*iTime;
    float canopy = fbm((uv+track)*1.75,3);
    vec3 bg = mix(vec3(0.001,0.004,0.008),vec3(0.024,0.064,0.072),
                  smoothstep(-0.58,0.7,canopy+0.24*uv.y));
    bg += vec3(1.36,0.52,0.083)*shaft*(0.80+0.57*canopy);
    for (int j=0;j<26;j++) {
        float id = float(j);
        vec3 h = hash32(vec2(id,1.87));
        vec2 p = uv+vec2(track.x,0.3*sin(0.12*iTime))*(1.1+1.6*h.y);
        float height = 1.97*h.z-1.25;
        float y = p.y-height;
        float lean = 0.21+0.45*(h.x-0.5)+0.032*sin(1.7*iTime+h.z*6.0);
        float x = mod(p.x+6.0*h.x-lean*(p.y+1.15)*(p.y+1.15)+3.0,6.0)-3.0;
        float sigma = 0.036+0.133*h.y;
        float blade = exp(-0.5*x*x/(sigma*sigma))*(1.0-smoothstep(-sigma,sigma,y));
        float ear = exp(-0.37*x*x/(sigma*sigma)-y*y/(0.033+sigma*sigma));
        float glint = exp(-0.65*pow(abs(x-0.68*sigma)/sigma,2.0));
        float light = 0.4+0.6*hash11(id+1.0);
        bg *= 1.0-0.46*blade;
        bg += vec3(0.11,0.088,0.046)*(0.16+2.4*shaft)*light*(0.29*blade+ear)*(0.27+glint);
    }
    // Backlit glints are imaged as aperture discs. Their position follows
    // the distant stems, with a narrower pupil near the edge of the lens.
    for (int j=0;j<19;j++) {
        vec3 h = hash32(vec2(float(j),21.8));
        vec2 center = vec2(0.84,0.012)+h.xy*vec2(1.22,1.22);
        center -= 0.14*vec2(sin(iTime*0.66+h.x),cos(iTime*0.46+h.y));
        vec2 d = uv-center;
        float r = length(d+0.18*center*dot(d,center))/(0.07+0.18*h.z);
        float disc = 1.0-smoothstep(0.68,1.1,r);
        bg += vec3(0.84,0.51,0.22)*disc*shaft*pow(h.y,1.8)*(0.44+0.56*r);
    }
    // Defocused meadow grass with staggered husks.
    for (int j=0;j<2;j++) {
        float side = j==0 ? -1.0 : 1.0;
        float bend = 0.042*sin(1.7*iTime+side);
        vec2 q = uv-vec2(side*1.55+0.045*sin(iTime*0.94+side),0.27-side*0.51);
        q.x += (-0.225*side-bend)*q.y-0.057*q.y*q.y;
        float blade = exp(-q.x*q.x*235.0)*(1.0-smoothstep(-0.09,0.08,q.y));
        float heads = 0.0;
        for(int k=0;k<10;k++){
            vec2 h = hash22(vec2(float(k),side));
            float flip = k%2==0 ? -1.0 : 1.0;
            vec2 r = q + vec2(0.0,float(k)*0.067);
            r.x -= flip*(0.028+0.064*h.x+(0.43+0.2*h.y)*r.y);
            heads += exp(-r.x*r.x*287.0-r.y*r.y*86.0);
        }
        float mass = blade*0.86+heads*0.82;
        vec3 glow = vec3(0.19,0.127,0.049)*(0.066+shaft*3.8);
        bg = mix(bg,glow+0.003,1.0-exp(-mass));
        bg += vec3(0.085,0.054,0.021)*mass*exp(-1.3*mass)*(0.23+shaft);
    }
    return bg*exp(-0.27*dot(uv,uv));
}

bool intersectSeed(vec3 ro, vec3 rd, mat3 cam, out float tSeed, out vec3 seedN, out vec3 seedCol, vec3 keyDir, vec3 rimDir) {
    tSeed = 1e5;
    seedN = vec3(0.0);
    seedCol = vec3(0.0);
    vec3 sc = vec3(0.0, -0.33, 0.0);
    vec2 hit = iSphere(ro, rd, sc, 0.40);
    if (hit.y < NEAR_Z) return false;

    float t = max(NEAR_Z/max(dot(rd,cam[2]),1e-5), hit.x);
    float tMax = hit.y;
    for (int i = 0; i < 100; i++) {
        vec3 p = ro + rd * t;
        float d = seedSDFOnly(p);
        if (d < 0.00032) {
            float zView = dot(p - ro, cam[2]);
            if (zView > NEAR_Z) {
                tSeed = t;
                float wm, cm, pm;
                seedSDF(p, wm, cm, pm);
                seedN = seedNormal(p);
                seedCol = shadeSeed(p, seedN, -rd, wm, cm, pm, keyDir, rimDir);
                return true;
            }
            return false;
        }
        t += max(d * 0.72, 0.0004);
        if (t > tMax) break;
    }
    return false;
}

vec3 raySegClosest(vec3 ro, vec3 rd, vec3 a, vec3 b) {
    vec3 ab = b - a;
    vec3 ao = ro - a;
    float ab2 = dot(ab, ab);
    float rdab = dot(rd, ab);
    float rdao = dot(rd, ao);
    float abao = dot(ab, ao);
    float denom = max(ab2 - rdab * rdab, 1e-8);
    float u = clamp((abao - rdab * rdao) / denom, 0.0, 1.0);
    float t = max(u * rdab - rdao, 0.0);
    u = clamp((abao + t * rdab) / max(ab2, 1e-8), 0.0, 1.0);
    return vec3(length((ro + rd * t) - (a + ab * u)), t, u);
}

// Real-time depth-sorted anisotropic 3D Gaussian splat renderer.
vec3 renderSplats(
    vec2 fragCoord, vec2 uv, vec3 ro, vec3 rd, mat3 cam, float focal,
    vec3 keyDir, vec3 rimDir, float time,
    out float outAlpha, out bool outHitSeed, out vec3 outBestTan, out float outBestId,
    out int outHitCount, out float outMinNearFade, out float outEllipseContour
) {
    float tSeed; vec3 seedN; vec3 seedCol;
    outHitSeed = intersectSeed(ro, rd, cam, tSeed, seedN, seedCol, keyDir, rimDir);
    float zSeedView = outHitSeed ? dot(ro + rd * tSeed - ro, cam[2]) : 1e5;

    float minVarPx = MIN_FOOTPRINT * MIN_FOOTPRINT;
    float maxRadiusPx = 2.0 * iResolution.y;
    vec2 fragPx = fragCoord - 0.5 * iResolution.xy;
    float pxScale = (2.0 / focal) / max(iResolution.y, 1.0);

    float hitZ[MAX_SPLAT_HITS];
    vec4 hitRGBA[MAX_SPLAT_HITS];
    int hitCount = 0;

    // Keep an optical-depth estimate of contributions behind the sorted
    // front layer. A dense lock must not flicker when a weak tail displaces it.
    vec4 farSum = vec4(0.0);
    float farTrans = 1.0;

    outBestTan = outHitSeed ? seedN : vec3(0.0);
    outBestId = outHitSeed ? 0.12 : 0.0;
    float bestDepth = zSeedView;
    outMinNearFade = 1.0;
    outEllipseContour = 0.0;

    // Conservative tuft sphere check around seed head.
    vec3 tuftCenter = vec3(0.0, 0.34, 0.0);
    vec3 ocT = tuftCenter - ro;
    float projT = dot(ocT, rd);
    float d2T = dot(ocT, ocT) - max(projT, 0.0) * max(projT, 0.0);
    if (d2T <= 1.48 * 1.48) {
        vec3 V = -rd;
        float invSplats = 1.0 / float(SPLATS_PER_FILAMENT);
        for (int i = 0; i < NUM_FILAMENTS; i++) {
            vec3 p0, p1, p2; float rRoot;
            evalFilamentControlPoints(i, time, p0, p1, p2, rRoot);

            vec3 midT; float midR;
            vec3 pMid = evalFilamentPoint(p0,p1,p2,rRoot,0.5,midT,midR);
            // Half-curve chord error is |P0-2P1+P2|/16 before crimp.
            // The extra margin covers the arc, waves and filter support.
            float padPx = 4.5 * max(MIN_FOOTPRINT, 1.0) * pxScale;
            float bound = length(p0-2.0*p1+p2)*0.0625 + 0.076 + (CAMERA_DIST+1.5)*padPx;
            bool hitH1 = raySegClosest(ro,rd,p0,pMid).x < bound;
            bool hitH2 = raySegClosest(ro,rd,pMid,p2).x < bound;
            if (!hitH1 && !hitH2) continue;

            int kStart = hitH1 ? 0 : (SPLATS_PER_FILAMENT / 2);
            int kEnd = hitH2 ? SPLATS_PER_FILAMENT : (SPLATS_PER_FILAMENT / 2);

            vec3 tPrev; float rPrev;
            vec3 pPrev = evalFilamentPoint(p0, p1, p2, rRoot, float(kStart) * invSplats, tPrev, rPrev);
            for (int k = 0; k < SPLATS_PER_FILAMENT; k++) {
                if (k < kStart || k >= kEnd) continue;
                float s1 = float(k + 1) * invSplats;
                float sMid = (float(k) + 0.5) * invSplats;
                vec3 tCur; float rCur;
                vec3 pCur = evalFilamentPoint(p0, p1, p2, rRoot, s1, tCur, rCur);
                vec3 mu; vec3 tMid; float rMid; float segLen;
                mat3 cov3D = evalFilamentSplat(k, pPrev, pCur, tPrev, tCur, rPrev, rCur, mu, tMid, rMid, segLen);
                pPrev = pCur; tPrev = tCur; rPrev = rCur;

                vec3 ocM = mu - ro;
                float zEst = dot(ocM, cam[2]);
                if (zEst <= NEAR_Z || (outHitSeed && zEst > zSeedView + segLen)) continue;
                float projM = dot(ocM, rd);
                float rWorld = 1.85 * segLen + 2.5 * rMid + zEst * padPx;
                if (dot(ocM, ocM) - max(projM, 0.0) * max(projM, 0.0) > rWorld * rWorld) continue;

                vec2 centerPx; vec3 conic; float radiusPx; float viewDepth; float opacityComp;
                // Mild lens blur outside the focal plane, integrated by the same EWA filter.
                float blur = (zEst-CAMERA_DIST)*iResolution.y*0.0042;
                if (!splatProject2D(mu, cov3D, ro, cam, focal, iResolution.xy,
                                    NEAR_Z, NEAR_FADE, minVarPx + blur*blur, maxRadiusPx,
                                    centerPx, conic, radiusPx, viewDepth, opacityComp)) {
                    continue;
                }

                vec2 dPx = fragPx - centerPx;
                if (dot(dPx, dPx) > radiusPx * radiusPx) continue;

                // Sort at the closest point of the strand, especially where its
                // projecting tail crosses the collar or another filament.
                vec3 lateral = tMid - rd*dot(rd,tMid);
                float ds = -dot(ocM,lateral)/max(dot(lateral,lateral),1e-5);
                viewDepth += clamp(ds,-segLen,segLen)*dot(tMid,cam[2]);
                if (outHitSeed && viewDepth > zSeedView) continue;
                float g = splatEval2D(dPx, conic);
                if (g <= 1e-4) continue;

                float alpha = clamp(0.86 * filamentTipFade(sMid) * opacityComp * g, 0.0, 0.99);
                vec3 fCol = shadeFilament(mu, tMid, V, sMid, keyDir, rimDir);

                // Diagnostic ellipse ring & near-plane fade tracking.
                float q = conic.x * dPx.x * dPx.x + 2.0 * conic.y * dPx.x * dPx.y + conic.z * dPx.y * dPx.y;
                float ring = exp(-18.0 * abs(sqrt(max(q, 0.0)) - 2.0));
                outEllipseContour = max(outEllipseContour, ring * clamp(opacityComp * 1.4, 0.25, 1.0));
                outMinNearFade = min(outMinNearFade, smoothstep(NEAR_Z, NEAR_Z + NEAR_FADE, viewDepth));

                if (viewDepth < bestDepth && alpha > 0.018) {
                    bestDepth = viewDepth;
                    outBestTan = tMid;
                    outBestId = 0.25 + 0.75 * hash11(float(i + 1));
                }

                // Front-to-back insertion sort of hitting splats per pixel.
                int pos = hitCount;
                for (int j = 0; j < MAX_SPLAT_HITS; j++) {
                    if (j >= hitCount) break;
                    if (viewDepth < hitZ[j]) {
                        pos = j;
                        break;
                    }
                }
                if (hitCount == MAX_SPLAT_HITS) {
                    vec4 last = hitRGBA[MAX_SPLAT_HITS-1];
                    if (pos == MAX_SPLAT_HITS) last = vec4(fCol,alpha);
                    farSum += vec4(last.rgb,1.0)*last.a;
                    farTrans *= 1.0-last.a;
                }
                if (hitCount < MAX_SPLAT_HITS) {
                    for (int j = MAX_SPLAT_HITS - 1; j > 0; j--) {
                        if (j <= hitCount && j > pos) {
                            hitZ[j] = hitZ[j - 1];
                            hitRGBA[j] = hitRGBA[j - 1];
                        }
                    }
                    hitZ[pos] = viewDepth;
                    hitRGBA[pos] = vec4(fCol, alpha);
                    hitCount++;
                } else if (pos < MAX_SPLAT_HITS) {
                    for (int j = MAX_SPLAT_HITS - 1; j > 0; j--) {
                        if (j > pos) {
                            hitZ[j] = hitZ[j - 1];
                            hitRGBA[j] = hitRGBA[j - 1];
                        }
                    }
                    hitZ[pos] = viewDepth;
                    hitRGBA[pos] = vec4(fCol, alpha);
                }
            }
        }
    }

    vec3 accumCol = vec3(0.0);
    float transmittance = 1.0;
    for (int k = 0; k < MAX_SPLAT_HITS; k++) {
        if (k >= hitCount) break;
        splatFrontToBackStep(accumCol, transmittance, hitRGBA[k].rgb, hitRGBA[k].a);
    }

    splatFrontToBackStep(accumCol, transmittance, farSum.rgb/max(farSum.a,1e-6), 1.0-farTrans);
    outAlpha = 1.0 - transmittance;
    outHitCount = hitCount;
    vec3 underCol = outHitSeed ? seedCol : backgroundColor(uv);
    // Resolve tiny wing notches and shell relief only inside the seed bound.
    if (iSphere(ro,rd,vec3(0.0,-0.33,0.0),0.34).y > NEAR_Z) {
        for (int j=1;j<4;j++) {
            vec2 subUv = uv + 2.0*aaOffset(j)/iResolution.y;
            float t; vec3 n, c;
            bool hit = intersectSeed(ro,cameraRay(cam,subUv,focal),cam,t,n,c,keyDir,rimDir);
            underCol += hit ? c : backgroundColor(subUv);
        }
        underCol *= 0.25;
    }
    return accumCol + transmittance * underCol;
}

// Supersampled ray/segment reference on the same strand positions.
vec3 renderCurveReference(
    vec2 fragCoord, vec3 roBase, mat3 cam, float focal,
    vec3 keyDir, vec3 rimDir, float time, out float outMeanAlpha, out float outSeedMask
) {
    vec3 sumLin = vec3(0.0);
    float sumAlpha = 0.0;
    float sumSeed = 0.0;

    // Pre-cull filaments once for the pixel neighborhood before the supersampling loop.
    vec2 centerUv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    vec3 centerRd = cameraRay(cam, centerUv, focal);
    float pxScale = (2.0 / focal) / max(iResolution.y, 1.0);
    int candFil[NUM_FILAMENTS];
    int candCount = 0;
    vec3 tuftCenter = vec3(0.0, 0.34, 0.0);
    vec3 ocT = tuftCenter - roBase;
    float projT = dot(ocT, centerRd);
    float d2T = dot(ocT, ocT) - max(projT, 0.0) * max(projT, 0.0);
    if (d2T <= 1.48 * 1.48) {
        for (int i = 0; i < NUM_FILAMENTS; i++) {
            vec3 p0, p1, p2; float rRoot;
            evalFilamentControlPoints(i, time, p0, p1, p2, rRoot);
            vec3 midT; float midR;
            vec3 mid = evalFilamentPoint(p0,p1,p2,rRoot,0.5,midT,midR);
            float pad = length(p0-2.0*p1+p2)*0.0625 + 0.068 + (CAMERA_DIST+1.5)*pxScale;
            if (min(raySegClosest(roBase,centerRd,p0,mid).x,raySegClosest(roBase,centerRd,mid,p2).x)<pad) {
                // One broad phase per pixel. Preserve the entire interval
                // between the first and last viable segments, including loops.
                vec3 prev = p0;
                int first = SPLATS_PER_FILAMENT;
                int last = 0;
                for (int k=1; k<=SPLATS_PER_FILAMENT; ++k) {
                    vec3 t; float r;
                    vec3 q = evalFilamentPoint(p0,p1,p2,rRoot,float(k)/float(SPLATS_PER_FILAMENT),t,r);
                    vec3 res = raySegClosest(roBase,centerRd,prev,q);
                    if (res.x <= rRoot + 1.7*pxScale*(res.y+0.08)) {
                        first = min(first,k-1);
                        last = k;
                    }
                    prev = q;
                }
                int stride = SPLATS_PER_FILAMENT+1;
                if (last>0) candFil[candCount++] = (i*stride+first)*stride+last;
            }
        }
    }
    vec2 seedBound = iSphere(roBase, centerRd, vec3(0.0, -0.33, 0.0), 0.43);
    if (candCount == 0 && seedBound.y < NEAR_Z) {
        outMeanAlpha = 0.0;
        outSeedMask = 0.0;
        return tonemapAgX(EXPOSURE * backgroundColor(centerUv));
    }

    vec3 backdrop = backgroundColor(centerUv);
    for (int s = 0; s < REF_SAMPLES; s++) {
        vec2 subCoord = fragCoord + aaOffset(s);
        vec2 subUv = (2.0 * subCoord - iResolution.xy) / iResolution.y;
        vec3 rd = cameraRay(cam, subUv, focal);

        float tSeed; vec3 seedN; vec3 seedCol;
        bool hitSeed = intersectSeed(roBase, rd, cam, tSeed, seedN, seedCol, keyDir, rimDir);
        if (hitSeed) sumSeed += 1.0;

        float hitT[MAX_REF_HITS];
        vec4 hitCol[MAX_REF_HITS];
        int hitCount = 0;

        if (candCount > 0) {
            vec3 V = -rd;
            for (int ci = 0; ci < NUM_FILAMENTS; ci++) {
                if (ci >= candCount) break;
                int stride = SPLATS_PER_FILAMENT+1;
                int last = candFil[ci]%stride;
                int first = (candFil[ci]/stride)%stride;
                int i = candFil[ci]/(stride*stride);
                vec3 p0, p1, p2; float rRoot;
                evalFilamentControlPoints(i, time, p0, p1, p2, rRoot);

                vec3 tPrev; float rPrev;
                vec3 pPrev = evalFilamentPoint(p0, p1, p2, rRoot, float(first)/float(SPLATS_PER_FILAMENT), tPrev, rPrev);
                float bestD = 1e5;
                float bestT = 1e5;
                float bestS = 0.0;
                vec3 bestTan = tPrev;
                float bestR = rPrev, bestFilter = 0.0;

                for (int k = first+1; k <= last; k++) {
                    float s1 = float(k) / float(SPLATS_PER_FILAMENT);
                    vec3 tCur; float rCur;
                    vec3 pCur = evalFilamentPoint(p0, p1, p2, rRoot, s1, tCur, rCur);
                    vec3 res = raySegClosest(roBase, rd, pPrev, pCur);
                    float rAt = mix(rPrev, rCur, res.z);
                    // Integrate both edges across the sub-sample footprint.
                    float filterR = 0.78 * pxScale * res.y / sqrt(float(REF_SAMPLES));
                    if (res.x <= rAt + filterR && res.x < bestD) {
                        bestFilter = max(filterR,1e-7);
                        bestD = res.x;
                        bestT = res.y;
                        bestS = mix(s1 - 1.0 / float(SPLATS_PER_FILAMENT), s1, res.z);
                        bestTan = normalize(mix(tPrev, tCur, res.z));
                        bestR = rAt;
                    }
                    pPrev = pCur; tPrev = tCur; rPrev = rCur;
                }

                if (bestD <= bestR + bestFilter && bestT > NEAR_Z && (!hitSeed || bestT < tSeed)) {
                    vec3 pHit = roBase + rd * bestT;
                    float zView = dot(pHit - roBase, cam[2]);
                    if (zView > NEAR_Z) {
                        float edge = smoothstep(-bestFilter,bestFilter,bestD+bestR)
                                   - smoothstep(-bestFilter,bestFilter,bestD-bestR);
                        float nearAlpha = edge*smoothstep(NEAR_Z, NEAR_Z + NEAR_FADE, zView);
                        if (nearAlpha > 1e-4) {
                            vec3 colF = shadeFilament(pHit, bestTan, V, bestS, keyDir, rimDir);
                            int pos = hitCount;
                            for (int j = 0; j < MAX_REF_HITS; j++) {
                                if (j >= hitCount) break;
                                if (zView < hitT[j]) { pos = j; break; }
                            }
                            if (hitCount < MAX_REF_HITS) {
                                for (int j = MAX_REF_HITS - 1; j > 0; j--) {
                                    if (j <= hitCount && j > pos) {
                                        hitT[j] = hitT[j - 1];
                                        hitCol[j] = hitCol[j - 1];
                                    }
                                }
                                hitT[pos] = zView;
                                hitCol[pos] = vec4(colF, 0.90 * filamentTipFade(bestS) * nearAlpha);
                                hitCount++;
                            } else if (pos < MAX_REF_HITS) {
                                for (int j = MAX_REF_HITS - 1; j > 0; j--) {
                                    if (j > pos) {
                                        hitT[j] = hitT[j - 1];
                                        hitCol[j] = hitCol[j - 1];
                                    }
                                }
                                hitT[pos] = zView;
                                hitCol[pos] = vec4(colF, 0.90 * filamentTipFade(bestS) * nearAlpha);
                            }
                        }
                    }
                }
            }
        }

        vec3 acc = vec3(0.0);
        float trans = 1.0;
        for (int j = 0; j < MAX_REF_HITS; j++) {
            if (j >= hitCount) break;
            splatFrontToBackStep(acc, trans, hitCol[j].rgb, hitCol[j].a);
        }
        sumAlpha += (1.0 - trans);
        vec3 under = hitSeed ? seedCol : backdrop;
        sumLin += tonemapAgX(EXPOSURE * (acc + trans * under));
    }

    outMeanAlpha = sumAlpha / float(REF_SAMPLES);
    outSeedMask = sumSeed / float(REF_SAMPLES);
    return sumLin / float(REF_SAMPLES);
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - iResolution.xy) / iResolution.y;
    float time = iTime;
    float tilt = CAMERA_TILT + 0.048*cos(CAMERA_TILT)*sin(time*1.15);
    float az = 0.17 + 0.115*sin(time*0.88);
    vec3 ta = vec3(-0.116 + 0.018*cos(time*1.23), 0.33 + 0.016*sin(time*1.87), 0.0);
    vec3 dirCam = vec3(cos(tilt) * sin(az), sin(tilt), cos(tilt) * cos(az));
    vec3 ro = ta + dirCam * CAMERA_DIST;
    mat3 cam = cameraMatrix(ro, ta, 0.0);
    float roll = -1.226 - 0.044*sin(time*1.68-0.19) - 0.021*cos(time*2.73);
    cam = cam * mat3(cos(roll),-sin(roll),0.0, sin(roll),cos(roll),0.0, 0.0,0.0,1.0);
    float focal = fovToFocal(FOV_DEG);
    vec3 rd = cameraRay(cam, uv, focal);

    vec3 keyDir = lightKeyDir();
    vec3 rimDir = lightRimDir();

#if RENDER_MODE == 1
    float refAlpha, refSeed;
    vec3 tonemapped = renderCurveReference(fragCoord, ro, cam, focal, keyDir, rimDir, time, refAlpha, refSeed);
    #if DEBUG_MODE == 5
        fragColor = vec4(refAlpha, refSeed, max(refAlpha, refSeed), 1.0);
        return;
    #endif
    fragColor = vec4(linearToSrgb(tonemapped) + ditherTPDF(fragCoord, iFrame), 1.0);
    return;
#endif

    float splatAlpha; bool hitSeed; vec3 bestTan; float bestId; int hitCount; float minNearFade; float ellipseContour;
    vec3 colLin = renderSplats(fragCoord, uv, ro, rd, cam, focal, keyDir, rimDir, time,
                               splatAlpha, hitSeed, bestTan, bestId, hitCount, minNearFade, ellipseContour);

#if DEBUG_MODE == 1
    vec3 elCol = mix(backgroundColor(uv) * 2.5, vec3(0.25, 0.85, 0.95), ellipseContour);
    elCol = mix(elCol, vec3(0.95, 0.72, 0.45), splatAlpha * 0.45);
    fragColor = vec4(linearToSrgb(tonemapAgX(EXPOSURE * elCol)), 1.0);
    return;
#elif DEBUG_MODE == 2
    vec3 nVis = (splatAlpha > 0.02 || hitSeed) ? debugNormal(bestTan) : vec3(0.03);
    fragColor = vec4(nVis, 1.0);
    return;
#elif DEBUG_MODE == 3
    vec3 idVis = (bestId > 0.0) ? debugIdColor(bestId * 24.0) : vec3(0.03);
    fragColor = vec4(idVis, 1.0);
    return;
#elif DEBUG_MODE == 4
    vec3 heat = debugHeat(float(hitCount) / float(MAX_SPLAT_HITS));
    heat = mix(vec3(0.15, 0.75, 1.0), heat, minNearFade);
    if (hitCount == 0) heat = hitSeed ? vec3(0.14, 0.10, 0.07) : vec3(0.028, 0.034, 0.048);
    fragColor = vec4(heat, 1.0);
    return;
#elif DEBUG_MODE == 5
    float seedMask = hitSeed ? 1.0 : 0.0;
    fragColor = vec4(splatAlpha, seedMask, max(splatAlpha, seedMask), 1.0);
    return;
#elif DEBUG_MODE == 6
    if (uv.x > 0.004) {
        float refAlpha, refSeed;
        vec3 refTm = renderCurveReference(fragCoord, ro, cam, focal, keyDir, rimDir, time, refAlpha, refSeed);
        fragColor = vec4(linearToSrgb(refTm) + ditherTPDF(fragCoord, iFrame), 1.0);
        return;
    } else if (abs(uv.x) <= 0.004) {
        fragColor = vec4(0.85, 0.88, 0.92, 1.0);
        return;
    }
#endif

    fragColor = vec4(linearToSrgb(tonemapAgX(EXPOSURE * colLin)) + ditherTPDF(fragCoord, iFrame), 1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
