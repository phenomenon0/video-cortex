#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-11-dandelion-seed-dispersal
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// Tetrahedral SDF gradient after Inigo Quilez (MIT).
// Near-plane & eigenvalue-guarded 2D covariance projection inspired by Michael Moroz (GSMath.cginc).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// =============================================================================
// 11 · dandelionSeedDispersal — Dandelion releasing seeds sideways over dark water
// =============================================================================
// Physical & literature grounding:
//   - Botanical architecture (Taraxacum officinale):
//     1. Close stationary seed head: slender curved herbaceous scape rising
//        from dark rippled pond water, 12 reflexed green-bronze involucre
//        bracts, pitted creamy-ochre receptacle dome, and 108 golden-angle
//        phyllotactic florets (fluted achene + slender beak + flaring silky
//        pappus umbrella) with a leeward release gap on the +X side.
//     2. Sideways drifting seed: a detached pappus-achene diaspore sailing
//        across the dark water on a seamless 3.0s wind loop, with the next
//        release blended in at the socket after the previous fruit exits.
//   - Primary references:
//     * Cummins et al. (2018), "A separated vortex ring underlies the flight
//       of the dandelion", Nature 562 — porous pappus filament spacing & drag.
//     * Marschner et al. (2003), ACM TOG 22(3) — cylindrical R, TT, TRT lobes.
//     * Yan et al. (2015), ACM TOG 34(6) — hollow-lumen forward TT wrap.
//     * Zwicker et al. (2001), "EWA Splatting" & Kerbl et al. (2023), 3DGS —
//       perspective Jacobian 2D covariance projection Sigma_2D = J Sigma J^T.
//     * Michael Moroz, VRChatGaussianSplatting (GSMath.cginc#L74) — finite
//       positive eigenvalue checks, frustum Jacobian clamping, and near-plane
//       splat discard to prevent singular covariance / giant-quad blowups.
//
// Optical & numerical approximations (explicit):
//   - Exact strands (uRenderMode == 0): analytical closest-point quadratic Bezier
//     segments with energy-preserving subpixel coverage and front-to-back
//     depth-sorted compositing (top-6 per-pixel depth buffer).
//   - Gaussian footprints (uRenderMode == 1): each filament segment is modeled
//     as an oriented 3D anisotropic ellipsoid Sigma_3D = sR^2 I + (sL^2 - sR^2) TT^T,
//     projected via frustum-clamped Jacobian J into 2D pixel covariance Sigma_2D,
//     checked for finite positive eigenvalues (lam1, lam2 > 0), clamped to a
//     minimum 0.48 px screen radius with area-preserving opacity compensation
//     sqrt((lam1*lam2)/(lam1'*lam2')), and guarded at the near plane (z > 0.08).
//   - Integrated opacity (uRenderMode == 2): outputs linear accumulated filament
//     opacity (1 - transmittance) across the scene for direct coverage parity.
//   - Water reflection: single-bounce Fresnel reflection evaluating twilight sky,
//     capillary wave specular glints, and analytic head/seed reflections.
//
// Documented entry points:
//   float headBodySDF(vec3 p, vec3 headC, out int matId, out float matAux)
//   vec3  headBodyNormal(vec3 p, vec3 headC)
//   vec3  evalPappusFilament(vec3 crown, vec3 axis, int id, int totalFil, float s,
//                            float len, float flare, float phase, float seed,
//                            out vec3 tangent, out float rad, float baseRad)
//   bool  evalGaussianFootprint(...)
//
// Supported uniform controls:
//   uResolution (vec2), uTime (float, seamless 3.0s loop, hero at t = 1.2)
//   uOpen (float)       0.0 = hero dispersal, 1.0 = wind-gust splay
//   uLightMode (int)    0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit
//   uCamMode (int)      0 = Hero framing, 1 = ~2.5x Macro close-up
//   uRenderMode (int)   0 = Exact strands (default), 1 = Gaussian footprints,
//                       2 = Integrated opacity, 3 = Gaussian ellipse diagnostic
//   uSupersample (int)  0 = 1x (default), 1 = 4x rotated-grid supersampling
//   uCamPos / uCamTarget (vec3), uCamFov (float, deg): optional camera override
//                       (active when length(uCamPos - uCamTarget) > 0.001)
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

uniform int   uRenderMode;
uniform int   uSupersample;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;

out vec4 fragColor;

const float PI       = 3.14159265359;
const float TAU      = 6.28318530718;
const float GOLDEN   = 2.39996322973;

const float WATER_Y  = -0.34;
const vec3  HEAD_POS = vec3(-0.38, 0.17, 0.02);
const float HEAD_R   = 0.056;

const int   NUM_HEAD_SEEDS  = 108;
const int   HEAD_FIL_COUNT  = 64;
const int   DRIFT_FIL_COUNT = 96;
const float NEAR_Z   = 0.08;

// -----------------------------------------------------------------------------
// Hash & Value Noise (David Hoskins hash-without-sine style)
// -----------------------------------------------------------------------------
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n = i.x + i.y * 57.0 + i.z * 113.0;
    return mix(
        mix(mix(hash11(n + 0.0),   hash11(n + 1.0),   u.x),
            mix(hash11(n + 57.0),  hash11(n + 58.0),  u.x), u.y),
        mix(mix(hash11(n + 113.0), hash11(n + 114.0), u.x),
            mix(hash11(n + 170.0), hash11(n + 171.0), u.x), u.y), u.z);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// -----------------------------------------------------------------------------
// Seamless 3.0s Wind & Release Choreography
// -----------------------------------------------------------------------------
float getLoopPhase(float t) {
    return fract(t / 3.0 + 0.054);
}

vec3 getHeadCenter(float phase, float openAmt) {
    float sway = 0.009 * sin(TAU * phase) + 0.005 * sin(2.0 * TAU * phase + 0.9);
    float gust = openAmt * 0.012 * (0.5 + 0.5 * sin(TAU * phase + 0.4));
    return HEAD_POS + vec3(sway + gust, -0.003 * abs(sway) * 10.0, 0.005 * cos(TAU * phase));
}

void evalDriftingSeedPose(float s, float phase, float openAmt,
                          out vec3 acheneBase, out vec3 axis, out float pappusFlare, out float vis) {
    vec3 hc=getHeadCenter(phase,openAmt);
    float a=TAU*s;
    vec3 socket=normalize(vec3(.92,.25,.32));
    float turn=smoothstep(.035,.29,s);
    axis=normalize(mix(socket,vec3(.20+.19*sin(2.*a+.9)+.11*openAmt,1.,.18+.15*sin(a)),turn));
    acheneBase=hc+socket*.052+vec3(.71*s+.066*sin(a)+.13*s*s*s,
        .049*sin(a)-.155*s,.82*sin(2.28*s)*smoothstep(0.,.23,s));
    pappusFlare=1.04+.045*sin(2.*a)+.09*openAmt;
    vis=smoothstep(0.,.05,s)*(1.-smoothstep(.92,1.,s));
}

// -----------------------------------------------------------------------------
// Stationary Dandelion Scape, Polar-Folded Bracts & Pitted Receptacle SDF
// -----------------------------------------------------------------------------
vec3 scapeCenter(float y, vec3 headC) {
    float t = clamp((y - (WATER_Y - 0.12)) / max(headC.y - 0.058 - (WATER_Y - 0.12), 1e-4), 0.0, 1.0);
    float bend = headC.x - HEAD_POS.x;
    // Graceful botanical S-curve rising out of water
    float x = HEAD_POS.x - 0.055 * (1.0 - t) + 0.022 * sin(t * PI * 1.1) + bend * t * t;
    float z = HEAD_POS.z - 0.022 * sin(t * PI) + (headC.z - HEAD_POS.z) * t * t;
    return vec3(x, y, z);
}

// Head Seed Phyllotaxis Helper (declared early for receptacle socket alignment)
void getHeadSeedTransform(int idx, vec3 headC, float phase, float openAmt,
                          out vec3 basePos, out vec3 dir, out float missing) {
    float fi = float(idx);
    float frac = (fi + 0.5) / float(NUM_HEAD_SEEDS);
    // Stop above the reflexed bract collar (yLocal >= -0.72)
    float yLocal = mix(1.0, -0.72, frac);
    float rHoriz = sqrt(max(1.0 - yLocal * yLocal, 0.0));
    float az = fi * GOLDEN + 0.35;
    vec3 nDir = normalize(vec3(rHoriz * cos(az), yLocal, rHoriz * sin(az)));

    missing = 0.0;
    if (dot(nDir,normalize(vec3(.92,.25,.32))) > .79 + .06*sin(fi)) {
        missing = 1.0;
    }

    float lean = smoothstep(0.25, 0.72, nDir.x) * (0.036 + 0.08 * openAmt);
    float sway = 0.030 * sin(TAU * phase + fi * 1.3) * (0.4 + 0.6 * max(nDir.x, 0.0));
    dir = normalize(nDir + vec3(lean + sway, 0.03 * openAmt, 0.02 * cos(TAU * phase + fi)));
    basePos = headC + nDir * (HEAD_R * .915 / length(nDir / vec3(1.,.86,1.)));
}

float waterHeight(vec2 xz, float phase, vec2 stemEntryXZ) {
    // Organic wind-warped multi-scale capillary ripples (strictly periodic over 3.0s)
    vec2 wp = xz + 0.16 * vec2(vnoise2(xz * 1.4 + 3.1) - 0.5, vnoise2(xz * 1.4 + 9.7) - 0.5);
    float distCam = length(xz - vec2(0.10, 1.95));
    float hiFade = exp(-0.18 * max(distCam - 1.2, 0.0));

    float w1 = sin(wp.x * 5.2 + wp.y * 2.8 - TAU * phase) * 0.0024;
    float w2 = sin(wp.x * 9.8 - wp.y * 6.4 + 2.0 * TAU * phase) * 0.0014;
    float w3 = sin(wp.x * 16.5 + wp.y * 12.0 - 3.0 * TAU * phase) * 0.00075;
    // Fine directional capillary wavelets to break glare into crisp water facets
    float w4 = sin(wp.x * 29.0 - wp.y * 18.0 + 4.0 * TAU * phase) * 0.00042 * hiFade;
    float w5 = sin(wp.x * 47.0 + wp.y * 34.0 - 5.0 * TAU * phase) * 0.00024 * hiFade;
    float w6 = sin(wp.x * 68.0 - wp.y * 51.0 + 6.0 * TAU * phase) * 0.00014 * hiFade;
    float micro = (vnoise2(xz * 7.5 + vec2(0.3, 0.7)) - 0.5) * 0.0014 * (0.45 + 0.55 * hiFade);

    float dStem = length(xz - stemEntryXZ);
    float ring = sin(dStem * 34.0 - 2.0 * TAU * phase) * exp(-dStem * 5.2) * 0.0016;
    // True hydrophilic capillary meniscus curving up at the stem wall (r ~ 0.0145)
    float meniscus = 0.0052 * exp(-max(dStem - 0.014, 0.0) / 0.010);
    return WATER_Y + w1 + w2 + w3 + w4 + w5 + w6 + micro + ring + meniscus;
}

vec3 waterNormal(vec2 xz, float phase, vec2 stemEntryXZ) {
    float distCam = length(xz - vec2(0.10, 1.95));
    float eps = mix(0.0030, 0.012, clamp((distCam - 1.0) / 6.0, 0.0, 1.0));
    float hC = waterHeight(xz, phase, stemEntryXZ);
    float hX = waterHeight(xz + vec2(eps, 0.0), phase, stemEntryXZ);
    float hZ = waterHeight(xz + vec2(0.0, eps), phase, stemEntryXZ);
    return normalize(vec3(hC - hX, eps, hC - hZ));
}

float receptaclePitField(vec3 uDir) {
    // Fast O(1) window around the matching phyllotactic index using trig recurrence
    float yCl = clamp(uDir.y, -0.72, 1.0);
    float fiEst = ((1.0 - yCl) / 1.72) * float(NUM_HEAD_SEEDS) - 0.5;
    int iCenter = int(clamp(floor(fiEst + 0.5), 0.0, float(NUM_HEAD_SEEDS - 1)));
    const float cG = cos(GOLDEN);
    const float sG = sin(GOLDEN);
    int iStart = max(iCenter - 14, 0);
    int iEnd = min(iCenter + 14, NUM_HEAD_SEEDS - 1);
    float az0 = float(iStart) * GOLDEN + 0.35;
    float cAz = cos(az0);
    float sAz = sin(az0);
    float minD2 = 10.0;
    for (int idx = 0; idx < 29; idx++) {
        int cur = iStart + idx;
        if (cur > iEnd) break;
        float frac = (float(cur) + 0.5) / float(NUM_HEAD_SEEDS);
        float yL = mix(1.0, -0.72, frac);
        float rH = sqrt(max(1.0 - yL * yL, 0.0));
        vec3 nD = vec3(rH * cAz, yL, rH * sAz);
        vec3 dv = uDir - nD;
        minD2 = min(minD2, dot(dv, dv));
        float nc = cAz * cG - sAz * sG;
        float ns = sAz * cG + cAz * sG;
        cAz = nc; sAz = ns;
    }
    return sqrt(minD2);
}

float headBodySDF(vec3 p, vec3 headC, out int matId, out float matAux) {
    // 1. Slender hollow herbaceous scape (stem)
    float yClamp = clamp(p.y, WATER_Y - 0.14, headC.y - 0.052);
    vec3 sc = scapeCenter(yClamp, headC);
    float tStem = clamp((yClamp - (WATER_Y - 0.14)) / max(headC.y - 0.052 - (WATER_Y - 0.14), 1e-4), 0.0, 1.0);
    float rStem = mix(0.0155, 0.0115, tStem) + 0.0058 * smoothstep(0.88, 1.0, tStem);
    vec2 scRel = p.xz - sc.xz;
    float angStem = atan(scRel.y, scRel.x);
    float ridge = 0.00024 * sin(angStem * 10.0 + p.y * 6.0) + 0.00014 * (vnoise3(p * 42.0) - 0.5);
    float dStem = length(p - sc) - (rStem + ridge);

    // 2. Creamy-ochre pitted receptacle dome with phyllotactic seed sockets
    vec3 qr = p - headC;
    vec3 qrS = qr / vec3(1.0, 0.86, 1.0);
    float dRec = (length(qrS) - HEAD_R) * 0.86;
    float pitAux = 0.0;
    if (abs(dRec) < 0.014) {
        vec3 uDir = normalize(qr + vec3(1e-6));
        float dPit = receptaclePitField(uDir);
        float maskTop = smoothstep(-0.34, -0.10, uDir.y);
        // Shallow socket rim + central attachment peg
        float rim = 0.0009 * smoothstep(0.24, 0.16, dPit) * smoothstep(0.09, 0.16, dPit);
        float cup = -0.0016 * smoothstep(0.16, 0.05, dPit);
        float peg = 0.0012 * smoothstep(0.055, 0.012, dPit);
        dRec -= (rim + cup + peg) * maskTop;
        pitAux = clamp(1.0 - dPit / 0.22, 0.0, 1.0) * maskTop;
    }

    float dHead = smin(dStem, dRec, 0.015);

    // 3. Polar-folded 12 lanceolate reflexed involucre bracts (alternating lengths)
    float dBracts = max(.02,length(p-headC)-.16);
    float bractAux = 0.0;
    vec3 qbRoot = p - (headC - vec3(0.0, 0.043, 0.0));
    if (dot(qbRoot, qbRoot) < 0.175 * 0.175) {
        float ang = atan(qbRoot.z, qbRoot.x);
        const float SEC = TAU / 12.0;
        float secIdx = floor((ang + 0.5 * SEC) / SEC);
        float locAng = ang - secIdx * SEC; secIdx=mod(secIdx,12.);
        float rXZ = length(qbRoot.xz);
        float rx = rXZ * cos(locAng);
        float rz = rXZ * sin(locAng);
        float ry = qbRoot.y;

        float isOuter = mod(abs(secIdx), 2.0);
        float bractLen = mix(0.066, 0.09, isOuter) + 0.038 * (hash11(secIdx * 3.1 + 0.7) - 0.5);
        float jitter = 0.032 * (hash11(secIdx * 5.7 + 1.3) - 0.5);
        float u = clamp(-ry / bractLen, 0.0, 1.0);
        // Reflexed curl outward, slight midrib keel, and pointed lanceolate taper
        float targetR = 0.017 + 0.004 * isOuter + 0.038 * sin(u * 2.3) + 0.008 * u * u + jitter * u;
        float halfW = 0.009 * pow(max(1.0 - u * 0.997, 1e-4), 0.72);
        float thick = mix(0.0040, 0.00048, u);
        // Elliptical cross-section with central keel ridge
        float keel = 0.0010 * exp(-abs(rz) / max(halfW * 0.28, 0.001));
        float qx = (rx - targetR + keel * 0.4) / max(thick + keel, 1e-4);
        float qz = rz / max(halfW, 1e-4);
        float dSec = max((length(vec2(qx, qz)) - 1.0) * min(thick, halfW),max(abs(rx-targetR)-thick-.0014,abs(rz)-halfW));
        float dy = max(ry - 0.002, -bractLen - ry);
        dBracts = max(dSec, dy) * 0.62;
        float edgeFrac = clamp(abs(rz) / max(halfW, 1e-4), 0.0, 1.0);
        bractAux = clamp(u * 0.75 + edgeFrac * 0.30, 0.0, 1.0);
    }

    matAux = tStem;
    if (dBracts < dHead) {
        matId = 2;
        matAux = bractAux;
        return dBracts;
    } else if (dRec < dStem + 0.008) {
        matId = 1;
        matAux = pitAux;
        return dHead;
    } else {
        matId = 0;
        return dHead;
    }
}

float headBodySDFOnly(vec3 p, vec3 headC) {
    int m; float a;
    return headBodySDF(p, headC, m, a);
}

// Fast stem+receptacle SDF for shadow rays (no bract folding needed)
float headShadowSDF(vec3 p, vec3 headC) {
    float yClamp = clamp(p.y, WATER_Y - 0.14, headC.y - 0.052);
    vec3 sc = scapeCenter(yClamp, headC);
    float dStem = length(p - sc) - 0.014;
    float dRec = length((p - headC) / vec3(1.0, 0.86, 1.0)) * 0.86 - HEAD_R;
    return min(dStem, dRec);
}

vec3 headBodyNormal(vec3 p, vec3 headC) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0012;
    return normalize(
        k.xyy * headBodySDFOnly(p + k.xyy * e, headC) +
        k.yyx * headBodySDFOnly(p + k.yyx * e, headC) +
        k.yxy * headBodySDFOnly(p + k.yxy * e, headC) +
        k.xxx * headBodySDFOnly(p + k.xxx * e, headC)
    );
}

// -----------------------------------------------------------------------------
// Analytic Tapered Achene + Beak Capsules
// -----------------------------------------------------------------------------
bool rayTaperedSeg(vec3 ro, vec3 rd, vec3 a, vec3 b, float rA, float rB,
                   out float tOut, out float uOut, out vec3 nOut) {
    vec3 ba = b - a;
    vec3 oa = ro - a;
    float baba = dot(ba, ba);
    float bard = dot(ba, rd);
    float baoa = dot(ba, oa);
    float rdoa = dot(rd, oa);

    float denom = max(baba - bard * bard, 1e-8);
    float u = clamp((baoa - bard * rdoa) / denom, 0.0, 1.0);
    float t = max(u * bard - rdoa, 0.0);
    u = clamp((baoa + t * bard) / max(baba, 1e-8), 0.0, 1.0);

    vec3 pAxis = a + ba * u;
    float r = mix(rA, rB, u);
    if(baba>.001){
        r*=.71+.48*sin(PI*pow(u,1.45))-.47*smoothstep(.84,1.,u);
        vec3 lateral=normalize(cross(ba,rd)+vec3(1e-9));
        float side=dot(lateral,ro+rd*t-pAxis)/r;
        float tooth=sin(85.*u+side*3.+sin(u*37.));
        r*=1.+.11*max(0.,tooth)*smoothstep(.35,.70,u);
    }
    vec3 pRay = ro + rd * t;
    float dist = length(pRay - pAxis);
    if (dist > r || t < NEAR_Z) return false;

    float dz = sqrt(max(r * r - dist * dist, 0.0));
    tOut = max(t - dz, NEAR_Z);
    vec3 pHit = ro + rd * tOut;
    uOut = clamp(dot(pHit - a, ba) / max(baba, 1e-8), 0.0, 1.0);
    vec3 axPt = a + ba * uOut;
    nOut = normalize(pHit - axPt + vec3(1e-6));
    return true;
}

// -----------------------------------------------------------------------------
// Orthonormal Basis & Quadratic Bezier Pappus Filament Evaluation
// -----------------------------------------------------------------------------
void makeBasis(vec3 axis, out vec3 b1, out vec3 b2) {
    // Parallel transport from +Y keeps azimuth continuous as the fruit pitches.
    b1=axis.y<-.9999 ? vec3(1.,0.,0.) : normalize(vec3(1.,0.,0.)-axis.x*(axis+vec3(0,1,0))/(1.+axis.y));
    b2 = cross(axis, b1);
}

vec3 evalPappusFilament(vec3 crown, vec3 axis, int id, int totalFil, float s,
                        float len, float flare, float phase, float seed,
                        out vec3 tangent, out float rad, float baseRad) {
    float fid = float(id);
    float ftot = max(float(totalFil), 1.0);
    vec3 rnd = hash31(fid * 2.17 + seed * 17.3 + 1.9);

    float tier = (totalFil > 16) ? mod(fid, 2.0) : 0.0;
    float az = fid * GOLDEN + .48*sin(3.*fid*GOLDEN+seed)*.25 + seed * 4.1 + (rnd.x - 0.5) * 0.18;
    float polar = mix(0.88, 1.425, (fid + 0.5) / ftot * 0.45 + 0.35 * tier + 0.20 * rnd.y) * flare;
    polar = clamp(polar, 0.42, 1.50);

    vec3 b1, b2;
    makeBasis(axis, b1, b2);
    vec3 radial = cos(az) * b1 + sin(az) * b2;
    vec3 dir = normalize(radial * sin(polar) + axis * cos(polar));

    vec3 p0 = crown + radial * (.0006 + .00035 * tier);
    vec3 p1 = p0 + normalize(mix(axis, dir, 0.71)) * (len * 0.48);

    float flutter = .002 * sin(TAU * phase * 2.0 + fid * 0.7 + seed * 3.0);
    vec3 p2 = p0 + dir * len * (.74+.30*rnd.z)
            + axis * (0.045 * len + flutter)
            + radial * ((rnd.z - 0.5) * 0.05 * len);

    float om = 1.0 - s;
    vec3 pos  = om * om * p0 + 2.0 * om * s * p1 + s * s * p2;
    vec3 dpos = 2.0 * om * (p1 - p0) + 2.0 * s * (p2 - p1);
    tangent = normalize(dpos + vec3(1e-6));

    // Fine botanical taper down to delicate gossamer tip
    rad = baseRad * mix(1.0, 0.29, pow(max(s, 0.0), 0.78));
    return pos;
}

float filamentTipFade(float s) {
    // Solid botanical attachment at s=0, silky gossamer fade toward s=1
    return 1.0 - 0.94 * smoothstep(0.72, 1.0, s);
}

// -----------------------------------------------------------------------------
// Exact Ray-Segment Closest Point & Energy-Preserving Subpixel Coverage
// -----------------------------------------------------------------------------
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

float exactStrandCoverage(float dist, float r, float pxWorld, float tipFade) {
    float halfW = max(r, 0.50 * pxWorld);
    float edge = 1.-smoothstep(halfW - 0.70 * pxWorld, halfW + 0.70 * pxWorld, dist);
    float thin = clamp((2.0 * r) / max(pxWorld, 1e-5), 0.0, 1.0);
    return edge * pow(max(thin, 1e-6), 0.88) * tipFade;
}

// -----------------------------------------------------------------------------
// Project 10: Projected 2D Anisotropic Gaussian Splat with Moroz-Style Guards
// -----------------------------------------------------------------------------
bool evalGaussianFootprint(vec3 p0, vec3 p1, float rMid, float sigmaLFactor, float tipFade,
                           vec3 ro, vec3 rt, vec3 up, vec3 fw,
                           float fPix, vec2 pxFrag, vec2 res,
                           out float outAlpha, out float outDepthZ,
                           out float outM2, out float outAniso) {
    outAlpha = 0.0;
    outDepthZ = 1e5;
    outM2 = 1e5;
    outAniso = 1.0;

    float z0 = dot(p0 - ro, fw);
    float z1 = dot(p1 - ro, fw);

    // Near-plane discard when entire segment lies behind NEAR_Z
    if (z0 <= NEAR_Z && z1 <= NEAR_Z) return false;

    // Clip segment cleanly against z = NEAR_Z to prevent partial near-plane holes
    vec3 c0 = p0;
    vec3 c1 = p1;
    if (z0 < NEAR_Z) {
        float tClip = clamp((NEAR_Z - z0) / max(z1 - z0, 1e-6), 0.0, 1.0);
        c0 = mix(p0, p1, tClip);
    } else if (z1 < NEAR_Z) {
        float tClip = clamp((NEAR_Z - z1) / max(z0 - z1, 1e-6), 0.0, 1.0);
        c1 = mix(p1, p0, tClip);
    }

    vec3 mu = 0.5 * (c0 + c1);
    vec3 d  = c1 - c0;
    float segLen = length(d);
    if (segLen < 1e-5) return false;
    vec3 T = d / segLen;

    vec3 pCam = vec3(dot(mu - ro, rt), dot(mu - ro, up), dot(mu - ro, fw));
    float zc = pCam.z;
    if (zc <= NEAR_Z) return false;

    float nearFade = smoothstep(NEAR_Z, NEAR_Z + 0.055, zc);

    float sigmaL = sigmaLFactor * segLen;
    float sigmaR = max(0.73 * rMid, 1e-5);

    float maxExtentPx = 3.2 * fPix * max(sigmaL, sigmaR) / zc + 3.0;
    vec2 pxCenter = fPix * pCam.xy / zc;
    vec2 q = pxFrag - pxCenter;
    if (abs(q.x) > maxExtentPx || abs(q.y) > maxExtentPx) return false;

    // Frustum-clamped perspective Jacobian (prevents peripheral giant-quad blowup)
    float limX = 1.25 * (0.5 * res.x / fPix);
    float limY = 1.25 * (0.5 * res.y / fPix);
    float tx = clamp(pCam.x / zc, -limX, limX) * zc;
    float ty = clamp(pCam.y / zc, -limY, limY) * zc;

    float invZ  = 1.0 / zc;
    float invZ2 = invZ * invZ;
    float j00 = fPix * invZ;
    float j02 = -fPix * tx * invZ2;
    float j12 = -fPix * ty * invZ2;

    vec3 tCam = vec3(dot(T, rt), dot(T, up), dot(T, fw));
    float sR2 = sigmaR * sigmaR;
    float dS2 = sigmaL * sigmaL - sR2;

    float j0T = j00 * tCam.x + j02 * tCam.z;
    float j1T = j00 * tCam.y + j12 * tCam.z;

    float a = sR2 * (j00 * j00 + j02 * j02) + dS2 * j0T * j0T;
    float c = sR2 * (j00 * j00 + j12 * j12) + dS2 * j1T * j1T;
    float b = sR2 * (j02 * j12)             + dS2 * j0T * j1T;

    float mid  = 0.5 * (a + c);
    float diff = 0.5 * (a - c);
    float disc = sqrt(max(diff * diff + b * b, 0.0));
    float lam1 = mid + disc;
    float lam2 = mid - disc;

    // Finite positive eigenvalue check (inspired by Michael Moroz GSMath.cginc#L74)
    if (!(lam1 > 0.0 && lam2 > 0.0) || isnan(lam1) || isinf(lam1) || isnan(lam2) || isinf(lam2)) {
        return false;
    }

    const float MIN_VAR = 0.48 * 0.48;
    float maxVar = (0.16 * res.y) * (0.16 * res.y);
    float lam1C = clamp(lam1, MIN_VAR, maxVar);
    float lam2C = clamp(lam2, MIN_VAR, maxVar);

    float comp = sqrt(clamp((lam1 * lam2) / max(lam1C * lam2C, 1e-12), 0.0, 1.0));

    vec2 v1;
    if (abs(b) > 1e-10) {
        v1 = (a >= c) ? normalize(vec2(lam1 - c, b)) : normalize(vec2(b, lam1 - a));
    } else {
        v1 = (a >= c) ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    }
    vec2 v2 = vec2(-v1.y, v1.x);

    float u1 = dot(q, v1);
    float u2 = dot(q, v2);
    float m2 = (u1 * u1) / lam1C + (u2 * u2) / lam2C;
    if (m2 > 9.5) return false;

    float gauss = exp(-0.5 * m2);
    outAlpha = clamp(0.96 * gauss * comp * nearFade * tipFade, 0.0, 0.98);
    outDepthZ = zc;
    outM2 = m2;
    outAniso = sqrt(lam1C / max(lam2C, 1e-6));
    return (outAlpha > 0.008);
}

// -----------------------------------------------------------------------------
// Lighting Rig & Cylindrical Fibre Shading (Marschner R/TT/TRT + Hollow Lumen)
// -----------------------------------------------------------------------------
struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig(int lightMode) {
    LightRig rig;
    if (lightMode == 2) {
        rig.keyDir  = normalize(vec3(0.95, 0.16, 0.22));
        rig.keyCol  = vec3(1.00, 0.88, 0.66) * 3.4;
        rig.fillDir = normalize(vec3(-0.65, 0.35, 0.55));
        rig.fillCol = vec3(0.36, 0.48, 0.72) * 0.28;
        rig.rimDir  = normalize(vec3(-0.85, 0.18, -0.42));
        rig.rimCol  = vec3(1.00, 0.92, 0.78) * 0.75;
    } else if (lightMode == 3) {
        rig.keyDir  = normalize(vec3(-0.18, 0.28, -0.94));
        rig.keyCol  = vec3(1.00, 0.90, 0.72) * 3.8;
        rig.fillDir = normalize(vec3(0.35, 0.35, 0.86));
        rig.fillCol = vec3(0.42, 0.54, 0.78) * 0.24;
        rig.rimDir  = normalize(vec3(0.30, 0.22, -0.93));
        rig.rimCol  = vec3(1.00, 0.95, 0.84) * 1.9;
    } else {
        rig.keyDir  = normalize(vec3(0.58, 0.38, 0.71));
        rig.keyCol  = vec3(1.00, 0.92, 0.80) * 2.5;
        rig.fillDir = normalize(vec3(-0.68, 0.42, 0.58));
        rig.fillCol = vec3(0.40, 0.54, 0.80) * 0.42;
        rig.rimDir  = normalize(vec3(0.16, 0.46, -0.87));
        rig.rimCol  = vec3(1.00, 0.95, 0.88) * 2.1;
    }
    return rig;
}

float gaussLobe(float x, float b) {
    return exp(-0.5 * (x * x) / (b * b)) / (b * 2.5066283);
}

vec3 shadeFilament(vec3 T, vec3 V, vec3 L, vec3 lCol, float sh, float seedTint, float lumenWarmth) {
    float sI = clamp(dot(L, T), -1.0, 1.0);
    float sR = clamp(dot(V, T), -1.0, 1.0);
    float tI = asin(sI);
    float tR = asin(sR);
    float th = 0.5 * (tI + tR);
    float td = 0.5 * (tI - tR);

    vec3 Lp = L - T * sI;
    vec3 Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-8)), -1.0, 1.0);
    float chalf = sqrt(0.5 + 0.5 * cphi);
    float shalf = sqrt(0.5 - 0.5 * cphi);
    float cd = max(cos(td), 0.28);
    float cI = sqrt(max(1.0 - sI * sI, 0.0));
    float norm = cI / (cd * cd);

    float om = 1.0 - cd * chalf;
    float om2 = om * om;
    float F = 0.045 + 0.955 * om2 * om2 * om;
    float beta = 0.16;
    vec3 tint = mix(vec3(0.93, 0.89, 0.82), vec3(0.99, 0.96, 0.90), seedTint);
    vec3 ttTint = mix(tint, vec3(1.00, 0.94, 0.80), lumenWarmth);

    vec3 R = vec3(F * 0.18 * chalf * gaussLobe(th, beta)) * norm;
    float shalf2 = shalf * shalf;
    float shalf4 = shalf2 * shalf2;
    float shalf12 = shalf4 * shalf4 * shalf4;
    float nTT = exp(-5.5 * chalf * chalf) * 0.38 + shalf12 * 0.95;
    vec3 TT = (1.0 - F) * (1.0 - F) * ttTint * 0.30 * nTT * gaussLobe(th, 0.78 * beta + 0.03) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * tint * tint * 0.075 * (0.4 + 0.6 * chalf) * gaussLobe(th, 1.8 * beta) * norm;
    vec3 diff = tint * 0.085 * cI * (0.40 + 0.60 * sh);

    return ((R + TRT) * sh + TT * mix(0.18, 1.0, sh) + diff) * lCol;
}

float shadeFilamentGray(vec3 T, vec3 V, vec3 L, float lLum, float sh) {
    vec3 c = shadeFilament(T, V, L, vec3(lLum), sh, 0.5, 0.0);
    return dot(c, vec3(0.299, 0.587, 0.114));
}

// Analytic spherical receptacle + porous pappus canopy self-shadowing
float headSphereShadow(vec3 p, vec3 L, vec3 headC) {
    vec3 oc = p - headC;
    float b = dot(oc, L);
    float dCore = 1.0;
    if (b < 0.0) {
        float dPerp = length(oc - L * b);
        dCore = smoothstep(HEAD_R * 0.82, HEAD_R * 1.50, dPerp) * 0.88 + 0.12;
    }
    // Soft hollow-canopy transmittance through neighboring pappus florets
    const float R_CANOPY = 0.285;
    float r2 = dot(oc, oc);
    float disc = b * b - (r2 - R_CANOPY * R_CANOPY);
    float canopyAtten = 1.0;
    if (disc > 0.0) {
        float tExit = -b + sqrt(disc);
        if (tExit > 0.0) {
            float chord = min(tExit, 2.0 * R_CANOPY);
            canopyAtten = exp(-1.15 * chord);
        }
    }
    return dCore * mix(0.36, 1.0, canopyAtten);
}

float headSoftShadow(vec3 p, vec3 L, vec3 headC) {
    float t = 0.025;
    float res = 1.0;
    for (int i = 0; i < 8; i++) {
        float h = headShadowSDF(p + L * t, headC);
        if (h < 0.001) return 0.12;
        res = min(res, 9.0 * h / t);
        t += max(h, 0.018);
        if (t > 0.65) break;
    }
    return clamp(res, 0.12, 1.0);
}

vec3 shadeSolidPBR(vec3 p, vec3 N, vec3 V, vec3 albedo, float rough, float transAmt,
                   LightRig rig, float shKey) {
    vec3 col = albedo * 0.14;
    for (int i = 0; i < 3; i++) {
        vec3 L  = (i == 0) ? rig.keyDir : (i == 1 ? rig.fillDir : rig.rimDir);
        vec3 lc = (i == 0) ? rig.keyCol : (i == 1 ? rig.fillCol : rig.rimCol);
        float sh = (i == 0) ? shKey : 1.0;
        float nl = max(dot(N, L), 0.0);
        vec3 H = normalize(L + V);
        float nh = max(dot(N, H), 0.0);
        float nv = max(dot(N, V), 0.02);
        float hv = max(dot(H, V), 0.0);
        float om = 1.0 - hv;
        float om2 = om * om;
        float F = 0.04 + 0.96 * om2 * om2 * om;
        float a2 = rough * rough * rough * rough;
        float denom = nh * nh * (a2 - 1.0) + 1.0;
        float D = a2 / max(PI * denom * denom, 1e-5);
        float spec = F * D / max(4.0 * nl * nv + 0.1, 0.1) * nl;

        float wrapNL = clamp((dot(N, L) + 0.25) / 1.25, 0.0, 1.0);
        float back = pow(max(dot(-V, L), 0.0), 3.0) * transAmt;
        col += ((albedo * (wrapNL / PI) + vec3(spec)) * sh + albedo * back) * lc;
    }
    return col;
}

float shadeSolidGray(vec3 p, vec3 N, vec3 V, float alb, float rough, LightRig rig, float shKey) {
    float dK = max(dot(N, rig.keyDir), 0.0) * shKey;
    float dF = max(dot(N, rig.fillDir), 0.0);
    float rim = pow(clamp(1.0 - max(dot(N, V), 0.0), 0.0, 1.0), 3.0) * (0.30 + 0.70 * max(dot(N, rig.rimDir), 0.0));
    vec3 H = normalize(rig.keyDir + V);
    float spec = pow(max(dot(N, H), 0.0), mix(48.0, 10.0, rough)) * shKey;
    return alb * (0.22 + 0.72 * dK + 0.24 * dF) + 0.14 * spec + 0.18 * rim;
}

vec3 evalSky(vec3 rd, LightRig rig, int lightMode) {
    vec3 zenith  = vec3(0.015, 0.023, 0.040);
    vec2 q=rd.xy;
    float grove=vnoise2(q*10.)+.48*vnoise2(q*24.)+.18*vnoise2(q*53.);
    vec3 c=mix(vec3(.004,.014,.019),vec3(.016,.049,.056),smoothstep(.32,1.38,grove));
    float sun=exp(-length((q-vec2(.050,.19))*vec2(5.,4.)));
    return c+vec3(.175,.093,.038)*sun*(.11+grove*grove)*smoothstep(.03,.19,q.y);
}

// -----------------------------------------------------------------------------
// Compact Depth-Sorted Front-to-Back Compositor (K = 6 fits in registers)
// -----------------------------------------------------------------------------
const int MAX_HITS = 6;

void insertDepthHit(inout float tArr[MAX_HITS], inout float aArr[MAX_HITS],
                    inout vec3 cArr[MAX_HITS], inout int count,
                    float tVal, float alpha, vec3 col) {
    if (alpha <= 0.002) return;
    if (count < MAX_HITS) {
        int idx = count;
        for (int k = MAX_HITS - 1; k >= 0; k--) {
            if (k < count && tArr[k] > tVal) {
                tArr[k + 1] = tArr[k];
                aArr[k + 1] = aArr[k];
                cArr[k + 1] = cArr[k];
                idx = k;
            }
        }
        tArr[idx] = tVal;
        aArr[idx] = alpha;
        cArr[idx] = col;
        count++;
    } else if (tVal < tArr[MAX_HITS - 1]) {
        int idx = MAX_HITS - 1;
        for (int k = MAX_HITS - 2; k >= 0; k--) {
            if (tArr[k] > tVal) {
                tArr[k + 1] = tArr[k];
                aArr[k + 1] = aArr[k];
                cArr[k + 1] = cArr[k];
                idx = k;
            }
        }
        tArr[idx] = tVal;
        aArr[idx] = alpha;
        cArr[idx] = col;
    }
}

// -----------------------------------------------------------------------------
// Single-Sample Scene Evaluator
// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float acesToneMapScalar(float x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec4 evaluateSample(vec2 fragCoord, float phase) {
    vec2 uv = (fragCoord - 0.5 * uResolution) / max(uResolution.y, 1.0);

    vec3 ro, ta;
    float fovDeg;
    if (length(uCamPos - uCamTarget) > 0.001) {
        ro = uCamPos;
        ta = uCamTarget;
        fovDeg = uCamFov > 1.0 ? uCamFov : 38.0;
    } else if (uCamMode == 1) {
        // ~2.5x macro close-up framing the stationary head receptacle, reflexed bracts & release notch
        ro = vec3(-.13, .49, 1.33);
        ta = vec3(-.35,.165,.02);
        fovDeg = 20.8;
    } else {
        ro = vec3(-0.05, 0.26, 1.95);
        ta = vec3(-0.10, 0.09, 0.00);
        fovDeg = 26.8;
    }

    vec3 fw = normalize(ta - ro);
    vec3 upHint = abs(fw.y) < 0.98 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, -1.0);
    vec3 rt = normalize(cross(fw, upHint));
    vec3 up = cross(rt, fw);
    float fovRad = radians(fovDeg);
    float fLen = 0.5 / tan(0.5 * fovRad);
    float fPix = uResolution.y * fLen;
    vec2 pxFrag = fragCoord - 0.5 * uResolution;
    vec3 rd = normalize(fw * fLen + rt * uv.x + up * uv.y);
    float pxScale = (2.0 * tan(0.5 * fovRad)) / max(uResolution.y, 1.0);

    vec3 headC = getHeadCenter(phase, uOpen);
    vec2 stemEntryXZ = scapeCenter(WATER_Y, headC).xz;
    LightRig rig = getLightRig(uLightMode);
    bool isGray = (uLightMode == 1);

    // 1. Dark Rippled Pond Water Plane (with exact stem-entry meniscus)
    float tWater = 1e5;
    if (rd.y < -0.002) {
        float tPlane = (WATER_Y - ro.y) / rd.y;
        if (tPlane > NEAR_Z && tPlane < 24.0) {
            vec3 pw = ro + rd * tPlane;
            float h = waterHeight(pw.xz, phase, stemEntryXZ);
            tPlane = (h - ro.y) / rd.y;
            if (tPlane > NEAR_Z && tPlane < 24.0) {
                tWater = tPlane;
            }
        }
    }

    // 2. Raymarch Stationary Head Body (Stem, Bracts, Receptacle)
    float tHead = tWater;
    bool hitHead = false;
    int headMat = 0;
    float headAux = 0.0;
    {
        float t = NEAR_Z;
        float tMax = min(tWater, 6.0);
        float tPrev = t;
        for (int i = 0; i < 140; i++) {
            vec3 p = ro + rd * t;
            float d = headBodySDFOnly(p, headC);
            if (d < 0.00036) {
                float lo = tPrev, hi = t;
                for (int k = 0; k < 4; k++) {
                    float mid = 0.5 * (lo + hi);
                    if (headBodySDFOnly(ro + rd * mid, headC) < 0.0004) hi = mid;
                    else lo = mid;
                }
                tHead = hi;
                hitHead = true;
                headBodySDF(ro + rd * tHead, headC, headMat, headAux);
                break;
            }
            tPrev = t;
            t += max(d * 0.68, 0.00015);
            if (t > tMax) break;
        }
    }

    float tSolid = hitHead ? tHead : tWater;
    vec3 solidN = vec3(0.0, 1.0, 0.0);
    int solidType = hitHead ? (1 + headMat) : (tWater < 1e4 ? 10 : 0);
    float solidAux = headAux;
    float solidAz = 0.0;

    // 3. Analytic Achene Capsules (tight bounding spheres; beaks rendered AA in Step 5)
    for (int i = 0; i < NUM_HEAD_SEEDS; i++) {
        vec3 baseP, sDir; float miss;
        getHeadSeedTransform(i, headC, phase, uOpen, baseP, sDir, miss);
        if (miss > 0.5) continue;

        vec3 acheneEnd = baseP + sDir * 0.042;
        vec3 midA = 0.5 * (baseP + acheneEnd);
        vec3 oc = ro - midA;
        float b = dot(oc, rd);
        if (b * b - (dot(oc, oc) - 0.028 * 0.028) < 0.0) continue;

        float tA, uA; vec3 nA;
        if (rayTaperedSeg(ro, rd, baseP, acheneEnd, 0.0022, 0.0044, tA, uA, nA) && tA < tSolid) {
            tSolid = tA;
            solidN = nA;
            solidType = 11;
            solidAux = uA;
            solidAz = atan(nA.z, nA.x+1e-8);
        }
    }

    for (int ds = 0; ds < 1; ds++) {
        float sVal = phase;
        vec3 dBase, dAxis; float dFlare, dVis;
        evalDriftingSeedPose(sVal, phase, uOpen, dBase, dAxis, dFlare, dVis);
        if (dVis < 0.01) continue;

        vec3 dAcheneEnd = dBase + dAxis * 0.042;
        vec3 dCrownPos = dAcheneEnd + dAxis * 0.118;
        vec3 midD = 0.5 * (dBase + dAcheneEnd);
        vec3 oc = ro - midD;
        float b = dot(oc, rd);
        if (b * b - (dot(oc, oc) - 0.045 * 0.045) >= 0.0) {
            float tA, uA; vec3 nA;
            if (rayTaperedSeg(ro, rd, dBase, dAcheneEnd, 0.0022*dVis, 0.0044*dVis, tA, uA, nA) && tA < tSolid) {
                tSolid = tA;
                solidN = nA;
                solidType = 11;
                solidAux = uA;
                solidAz = atan(nA.z, nA.x+1e-8);
            }
        }
        // Small discoid pappus-collar receptacle at the apex of the drifting seed beak
        vec3 collarBase = dCrownPos - dAxis * 0.0035;
        vec3 collarTop  = dCrownPos + dAxis * 0.0010;
        vec3 ocC = ro - dCrownPos;
        float bC = dot(ocC, rd);
        if (bC * bC - (dot(ocC, ocC) - 0.009 * 0.009) >= 0.0) {
            float tC, uC; vec3 nC;
            if (rayTaperedSeg(ro, rd, collarBase, collarTop, 0.0012*dVis, 0.0023*dVis, tC, uC, nC) && tC < tSolid) {
                float zC = tC * max(dot(rd, fw), 0.05);
                if (zC > NEAR_Z + 0.035) {
                    tSolid = tC;
                    solidN = nC;
                    solidType = 12;
                    solidAux = uC;
                    solidAz = atan(nC.z, nC.x);
                }
            }
        }
    }

    // 4. Shade Solid / Dark Water / Twilight Sky
    vec3 baseCol = vec3(0.0);
    if (solidType == 0) {
        if (isGray) {
            baseCol = vec3(mix(0.11, 0.075, clamp(rd.y * 0.6 + 0.4, 0.0, 1.0)));
        } else {
            baseCol = evalSky(rd, rig, uLightMode);
        }
    } else if (solidType == 10) {
        vec3 pw = ro + rd * tSolid;
        vec3 Nw = waterNormal(pw.xz, phase, stemEntryXZ);
        vec3 V = -rd;
        float nv = max(dot(Nw, V), 0.02);
        float om = 1.0 - nv;
        float om2 = om * om;
        float fres = 0.03 + 0.97 * om2 * om2 * om;

        vec3 rRd = reflect(rd, Nw);
        rRd.y = max(rRd.y, 0.012);

        // Wave-broken Fresnel shimmer from dandelion head, stem, & drifting seed on dark water
        float waveFacet = smoothstep(0.006, 0.042, abs(Nw.x) * 0.8 + abs(Nw.z) * 1.3);
        float refHeadGlow = 0.0;
        {
            vec3 toH = normalize(headC - pw);
            float angDist = length(rRd - toH) * length(headC - pw);
            refHeadGlow = smoothstep(0.22, 0.09, angDist) * 0.085 * step(0.0, dot(rRd, toH));
            refHeadGlow *= mix(0.25, 1.0, smoothstep(0.03, 0.08, angDist)) * (0.35 + 0.65 * waveFacet);
        }
        float refDriftGlow = 0.0;
        {
            vec3 dBase, dAxis; float dFlare, dVis;
            evalDriftingSeedPose(phase, phase, uOpen, dBase, dAxis, dFlare, dVis);
            vec3 dCrown = dBase + dAxis * 0.160;
            vec3 toD = normalize(dCrown - pw);
            float angDist = length(rRd - toD) * length(dCrown - pw);
            float fadeDist = exp(-0.45 * dot(pw.xz - dCrown.xz, pw.xz - dCrown.xz));
            refDriftGlow = smoothstep(0.09, 0.015, angDist) * 0.075 * dVis * waveFacet * fadeDist;
        }
        float refStemMask = 0.0;
        {
            vec2 relS = pw.xz - stemEntryXZ;
            if (dot(relS, relS) < 0.30 * 0.30) {
                vec3 sBot = vec3(stemEntryXZ.x, WATER_Y, stemEntryXZ.y);
                vec3 sTop = scapeCenter(headC.y - 0.058, headC);
                vec3 sr = raySegClosest(pw, rRd, sBot, sTop);
                float tFade = exp(-sr.y * 1.6);
                refStemMask = smoothstep(0.022, 0.010, sr.x) * tFade * 0.55;
            }
        }

        // Tight capillary meniscus contact collar (centered accurately at stemEntryXZ)
        float dStemW = length(pw.xz - stemEntryXZ);
        float stemContact = mix(0.68, 1.0, smoothstep(0.014, 0.028, dStemW));
        float meniscusSheen = exp(-max(dStemW - 0.014, 0.0) / 0.009) * 0.18;

        if (isGray) {
            float skyG = mix(0.105, 0.070, clamp(rRd.y * 0.6 + 0.4, 0.0, 1.0));
            float deepG = 0.036;
            float specG = pow(max(dot(Nw, normalize(rig.keyDir + V)), 0.0), 480.0) * 0.18;
            float lum = mix(deepG, skyG, fres) * stemContact + specG + meniscusSheen + (refHeadGlow + refDriftGlow + refStemMask * 0.4) * 0.28;
            baseCol = vec3(lum);
        } else {
            vec3 reflSky = evalSky(rRd, rig, uLightMode);
            vec3 reflObj = vec3(0.75, 0.72, 0.66) * (refHeadGlow + refDriftGlow)
                         + vec3(0.16, 0.21, 0.09) * refStemMask;
            vec3 deepWater = vec3(0.007, 0.013, 0.022);
            vec3 specCol = vec3(0.0);
            float specGain = (uLightMode == 0) ? 0.07 : 0.12;
            float specExp = (uLightMode == 0) ? 720.0 : 620.0;
            int maxSpecLights = (uLightMode == 0) ? 2 : 3;
            for (int i = 0; i < 3; i++) {
                if (i >= maxSpecLights) break;
                vec3 L  = (i == 0) ? rig.keyDir : (i == 1 ? rig.fillDir : rig.rimDir);
                vec3 lc = (i == 0) ? rig.keyCol : (i == 1 ? rig.fillCol : rig.rimCol);
                vec3 H = normalize(L + V);
                float sp = pow(max(dot(Nw, H), 0.0), specExp) * specGain;
                specCol += lc * sp;
            }
            float distFade = 1.0 - exp(-0.018 * pw.z * pw.z);
            baseCol = mix(deepWater, reflSky + reflObj, clamp(fres * 0.85 + 0.04, 0.0, 0.85)) * stemContact
                    + specCol + reflSky * meniscusSheen;
            float shimmer=exp(-42.*abs(rRd.x-.050)-19.*abs(rRd.y-.19));
            baseCol+=vec3(1.,.64,.32)*shimmer*1.18*smoothstep(.027,.073,Nw.z+.032);
            baseCol=mix(baseCol,evalSky(rd,rig,uLightMode),smoothstep(2.2,10.,-pw.z));
        }
    } else {
        vec3 pHit = ro + rd * tSolid;
        vec3 V = -rd;
        if (solidType <= 3) solidN = headBodyNormal(pHit, headC);
        float shKey = headSoftShadow(pHit + solidN * 0.010, rig.keyDir, headC);

        if (isGray) {
            float alb = 0.40;
            if (solidType == 1) alb = 0.32;
            else if (solidType == 2) alb = 0.54;
            else if (solidType == 3) alb = 0.27;
            else if (solidType == 11) alb = 0.30;
            else if (solidType == 12) alb = 0.50;
            float rgh = (solidType == 2) ? 0.68 : 0.48;
            baseCol = vec3(shadeSolidGray(pHit, solidN, V, alb, rgh, rig, shKey));
        } else {
            vec3 alb = vec3(0.14, 0.19, 0.08);
            float rgh = 0.54;
            float trn = 0.22;
            if (solidType == 1) {
                float gn = vnoise3(pHit * vec3(340.,22.,340.));
                float neckWarm = smoothstep(0.82, 1.0, solidAux);
                alb = mix(vec3(0.10, 0.15, 0.06), vec3(0.19, 0.18, 0.10), solidAux * 0.55 + gn * 0.25);
                alb = mix(alb, vec3(0.24, 0.15, 0.11), neckWarm * 0.38);
                alb*=.46+.75*gn+.23*vnoise3(pHit*vec3(1300.,50.,1300.)); rgh = 0.50; trn = 0.26;
            } else if (solidType == 2) {
                // Socket center warm-ochre tan, raised socket rim creamy-ivory
                float micro = vnoise3(pHit * 85.0);
                alb = mix(vec3(0.45, 0.39, 0.24), vec3(0.27, 0.21, 0.12), clamp(solidAux, 0.0, 1.0));
                alb *= 0.92 + 0.16 * micro;
                rgh = 0.72; trn = 0.08;
            } else if (solidType == 3) {
                // Lanceolate involucre bracts: fresh olive base, papery dry bronze margin/tip
                float vein = vnoise3(vec3(pHit.x * 55.0, pHit.y * 12.0, pHit.z * 55.0));
                vec3 baseGreen = mix(vec3(0.09, 0.14, 0.05), vec3(0.14, 0.18, 0.07), vein);
                vec3 dryTip = vec3(0.27, 0.20, 0.10);
                alb = mix(baseGreen, dryTip, smoothstep(0.35, 0.95, solidAux));
                rgh = mix(0.48, 0.72, solidAux); trn = 0.28 * (1.0 - 0.5 * solidAux);
            } else if (solidType == 11) {
                // Longitudinal ribs along achene length
                float rib = sin(solidAz * 9.0 + vnoise3(pHit * 50.0) * 1.2);
                alb = mix(vec3(0.13, 0.08, 0.04), vec3(0.24, 0.15, 0.07), 0.5 + 0.5 * rib);
                alb*=.6+.55*vnoise3(pHit*940.)+.26*sin(85.*solidAux+solidAz*4.+sin(solidAux*37.))*smoothstep(.4,.68,solidAux); rgh = 0.52; trn = 0.14;
            } else if (solidType == 12) {
                alb = vec3(0.36, 0.31, 0.21);
                rgh = 0.52; trn = 0.24;
            }
            baseCol = shadeSolidPBR(pHit, solidN, V, alb, rgh, trn, rig, shKey);
            float rim=pow(max(0.,1.-abs(dot(solidN,V))),2.);
            baseCol*=.22+.42*max(0.,solidN.x)+.4*smoothstep(.11,.43,length(pHit-headC));
            baseCol+=vec3(.47,.25,.068)*rim*max(0.,solidN.x);
        }
    }

    // 5. Filament / Gaussian Splat Evaluation (Depth-Sorted Front-to-Back)
    float tArr[MAX_HITS];
    float aArr[MAX_HITS];
    vec3  cArr[MAX_HITS];
    int   hitCount = 0;
    for (int k = 0; k < MAX_HITS; k++) {
        tArr[k] = 1e5; aArr[k] = 0.0; cArr[k] = vec3(0.0);
    }

    bool useGauss = (uRenderMode == 1 || uRenderMode == 3);
    vec3 V = -rd;
    float cosRay = max(dot(rd, fw), 0.05);
    float zSolid = tSolid * cosRay;

    // 5A. Stationary Head Seeds' Beaks + Pappus Umbrellas (108 sites x 64 filaments x 4 segments)
    for (int i = 0; i < NUM_HEAD_SEEDS; i++) {
        vec3 baseP, sDir; float miss;
        getHeadSeedTransform(i, headC, phase, uOpen, baseP, sDir, miss);
        if (miss > 0.5) continue;

        vec3 acheneEnd = baseP + sDir * 0.042;
        vec3 crown = acheneEnd + sDir * 0.118;

        // Smooth AA beak strand
        {
            vec3 midB = 0.5 * (acheneEnd + crown);
            vec3 ocB = ro - midB;
            float bB = dot(ocB, rd);
            if (bB * bB - (dot(ocB, ocB) - 0.066 * 0.066) >= 0.0) {
                vec3 resB = raySegClosest(ro, rd, acheneEnd, crown);
                float zB = resB.y * cosRay;
                if (zB > NEAR_Z && zB < zSolid) {
                    float covB = exactStrandCoverage(resB.x, mix(0.00083, 0.00049, resB.z), resB.y * pxScale, 1.0);
                    if (covB > 0.003) {
                        vec3 bCol = isGray ? vec3(0.45) : vec3(0.25, 0.19, 0.12) * (0.45 + 0.55 * headSphereShadow(ro + rd * resB.y, rig.keyDir, headC));
                        insertDepthHit(tArr, aArr, cArr, hitCount, zB, covB, bCol);
                    }
                }
            }
        }

        vec3 pappusCenter = crown + sDir * 0.042;
        vec3 oc = ro - pappusCenter;
        float b = dot(oc, rd);
        float c = dot(oc, oc) - 0.119 * 0.119;
        if (b * b - c < 0.0) continue;

        float seedId = float(i) * 1.37 + 2.1;
        for (int f = 0; f < HEAD_FIL_COUNT; f++) {
            vec3 tPrev; float rPrev;
            vec3 pPrev = evalPappusFilament(crown, sDir, f, HEAD_FIL_COUNT, 0.0,
                                            0.089, 1.05 + 0.10 * uOpen, phase, seedId, tPrev, rPrev, 0.00025);

            float bestAlpha = 0.0;
            float bestT = 1e5;
            vec3  bestPos = pPrev;
            vec3  bestTan = tPrev;
            float bestM2 = 1e5;
            float bestAniso = 1.0;

            const int H_SEGS = 4;
            for (int seg = 1; seg <= H_SEGS; seg++) {
                float s0 = float(seg - 1) / float(H_SEGS);
                float s1 = float(seg) / float(H_SEGS);
                vec3 tCur; float rCur;
                vec3 pCur = evalPappusFilament(crown, sDir, f, HEAD_FIL_COUNT, s1,
                                               0.089, 1.05 + 0.10 * uOpen, phase, seedId, tCur, rCur, 0.00025);

                if (useGauss) {
                    float aG, zG, m2G, anG;
                    float rMid = 0.5 * (rPrev + rCur);
                    float sLF = (seg == 1) ? 0.42 : 0.56;
                    float tf = filamentTipFade(0.5 * (s0 + s1));
                    if (evalGaussianFootprint(pPrev, pCur, rMid, sLF, tf, ro, rt, up, fw, fPix, pxFrag, uResolution,
                                              aG, zG, m2G, anG)) {
                        if (zG < zSolid && aG > bestAlpha) {
                            bestAlpha = aG;
                            bestT = zG;
                            bestPos = 0.5 * (pPrev + pCur);
                            bestTan = normalize(mix(tPrev, tCur, 0.5));
                            bestM2 = m2G;
                            bestAniso = anG;
                        }
                    }
                } else {
                    vec3 res = raySegClosest(ro, rd, pPrev, pCur);
                    float zR = res.y * cosRay;
                    if (zR > NEAR_Z && zR < zSolid) {
                        float rMid = mix(rPrev, rCur, res.z);
                        float tf = filamentTipFade(mix(s0, s1, res.z));
                        float coc=.00096*smoothstep(.025,.22,headC.z-pCur.z+.05)*smoothstep(.0,.38,s1);
                        float cov = exactStrandCoverage(res.x, rMid, res.y * pxScale+coc, tf);
                        if (cov > bestAlpha) {
                            bestAlpha = cov;
                            bestT = zR;
                            bestPos = ro + rd * res.y;
                            bestTan = normalize(mix(tPrev, tCur, res.z));
                        }
                    }
                }
                pPrev = pCur; tPrev = tCur; rPrev = rCur;
            }

            if (bestAlpha > 0.003) {
                vec3 fCol;
                float filTone = hash11(seedId * 3.7 + float(f) * 1.9);
                float lumenWarm = (uLightMode == 3) ? 0.85 : 0.35;
                if (uRenderMode == 3) {
                    float ring = smoothstep(0.18, 0.0, abs(bestM2 - 1.0)) + 0.6 * smoothstep(0.24, 0.0, abs(bestM2 - 4.0));
                    vec3 anisoCol = mix(vec3(0.25, 0.65, 1.0), vec3(1.0, 0.55, 0.18), clamp((bestAniso - 1.0) / 8.0, 0.0, 1.0));
                    fCol = anisoCol * (0.45 + 0.55 * exp(-0.5 * bestM2)) + vec3(1.0) * ring;
                } else if (isGray) {
                    float shK = headSphereShadow(bestPos, rig.keyDir, headC);
                    float shR = headSphereShadow(bestPos, rig.rimDir, headC);
                    float lum = shadeFilamentGray(bestTan, V, rig.keyDir, dot(rig.keyCol, vec3(0.299, 0.587, 0.114)), shK)
                              + shadeFilamentGray(bestTan, V, rig.fillDir, dot(rig.fillCol, vec3(0.299, 0.587, 0.114)), 0.85)
                              + shadeFilamentGray(bestTan, V, rig.rimDir, dot(rig.rimCol, vec3(0.299, 0.587, 0.114)), shR);
                    fCol = vec3(lum);
                } else {
                    float shK = headSphereShadow(bestPos, rig.keyDir, headC);
                    float shR = headSphereShadow(bestPos, rig.rimDir, headC);
                    fCol = shadeFilament(bestTan, V, rig.keyDir,  rig.keyCol,  shK, filTone * 0.7, lumenWarm)
                         + shadeFilament(bestTan, V, rig.fillDir, rig.fillCol, 0.85, filTone * 0.7, lumenWarm)
                         + shadeFilament(bestTan, V, rig.rimDir,  rig.rimCol,  shR, filTone * 0.7, lumenWarm);
                }
                if(!isGray && uRenderMode!=3){
                    vec3 rel=bestPos-headC;
                    float sun=smoothstep(-.15,.24,dot(rel,vec3(.69,.75,-.25)));
                    fCol*=mix(vec3(.30,.36,.43),vec3(1.55,1.38,1.12),sun)*(.52+.74*filTone);
                }
                insertDepthHit(tArr, aArr, cArr, hitCount, bestT, bestAlpha, fCol);
            }
        }
    }

    // 5B. Drifting Seed's AA Beak + Rich 96-Filament Pappus Umbrella
    for (int ds = 0; ds < 1; ds++) {
        float sVal = phase;
        vec3 dBase, dAxis; float dFlare, dVis;
        evalDriftingSeedPose(sVal, phase, uOpen, dBase, dAxis, dFlare, dVis);
        if (dVis < 0.01) continue;

        vec3 dAcheneEnd = dBase + dAxis * 0.042;
        vec3 dCrown = dAcheneEnd + dAxis * 0.118;

        // Smooth AA beak strand for drifting seed
        {
            vec3 midB = 0.5 * (dAcheneEnd + dCrown);
            vec3 ocB = ro - midB;
            float bB = dot(ocB, rd);
            if (bB * bB - (dot(ocB, ocB) - 0.095 * 0.095) >= 0.0) {
                vec3 resB = raySegClosest(ro, rd, dAcheneEnd, dCrown);
                float zB = resB.y * cosRay;
                if (zB > NEAR_Z && zB < zSolid) {
                    float nearB = smoothstep(NEAR_Z, NEAR_Z + 0.045, zB);
                    float covB = exactStrandCoverage(resB.x, mix(0.00083, 0.00049, resB.z), resB.y * pxScale, 1.0) * dVis * nearB;
                    if (covB > 0.003) {
                        vec3 bCol = isGray ? vec3(0.55) : (vec3(0.42, 0.35, 0.24) * 0.85 + vec3(0.22, 0.19, 0.14) * rig.keyCol.r * 0.25);
                        insertDepthHit(tArr, aArr, cArr, hitCount, zB, covB, bCol);
                    }
                }
            }
        }

        vec3 pappusCenter = dCrown + dAxis * .028;
        vec3 oc = ro - pappusCenter;
        float b = dot(oc, rd);
        float c = dot(oc, oc) - 0.12 * 0.12;
        if (b * b - c < 0.0) continue;

        float seedId = 71.3;
        for (int f = 0; f < DRIFT_FIL_COUNT; f++) {
            vec3 tPrev; float rPrev;
            vec3 pPrev = evalPappusFilament(dCrown, dAxis, f, DRIFT_FIL_COUNT, 0.0,
                                            0.096, dFlare, phase, seedId, tPrev, rPrev, 0.00022);

            float bestAlpha = 0.0;
            float bestT = 1e5;
            vec3  bestPos = pPrev;
            vec3  bestTan = tPrev;
            float bestM2 = 1e5;
            float bestAniso = 1.0;

            const int D_SEGS = 7;
            float s0 = 0.0;
            for (int seg = 1; seg <= D_SEGS; seg++) {
                float uSeg = float(seg) / float(D_SEGS);
                float s1 = uSeg * mix(1.0, sqrt(uSeg), 0.70);
                vec3 tCur; float rCur;
                vec3 pCur = evalPappusFilament(dCrown, dAxis, f, DRIFT_FIL_COUNT, s1,
                                               0.096, dFlare, phase, seedId, tCur, rCur, 0.00022);

                if (useGauss) {
                    float aG, zG, m2G, anG;
                    float rMid = 0.5 * (rPrev + rCur);
                    float sLF = (seg == 1) ? 0.38 : 0.56;
                    float tf = filamentTipFade(0.5 * (s0 + s1));
                    if (evalGaussianFootprint(pPrev, pCur, rMid, sLF, tf, ro, rt, up, fw, fPix, pxFrag, uResolution,
                                              aG, zG, m2G, anG)) {
                        aG *= dVis;
                        if (zG < zSolid + 0.005 && aG > bestAlpha) {
                            bestAlpha = aG;
                            bestT = zG;
                            bestPos = 0.5 * (pPrev + pCur);
                            bestTan = normalize(mix(tPrev, tCur, 0.5));
                            bestM2 = m2G;
                            bestAniso = anG;
                        }
                    }
                } else {
                    vec3 res = raySegClosest(ro, rd, pPrev, pCur);
                    float zR = res.y * cosRay;
                    if (zR > NEAR_Z && zR < zSolid + 0.005) {
                        float rMid = mix(rPrev, rCur, res.z);
                        float tf = filamentTipFade(mix(s0, s1, res.z));
                        float nearR = smoothstep(NEAR_Z, NEAR_Z + 0.035, zR);
                        float cov = exactStrandCoverage(res.x, rMid, res.y * pxScale, tf) * dVis * nearR;
                        if (cov > bestAlpha) {
                            bestAlpha = cov;
                            bestT = zR;
                            bestPos = ro + rd * res.y;
                            bestTan = normalize(mix(tPrev, tCur, res.z));
                        }
                    }
                }
                s0 = s1;
                pPrev = pCur; tPrev = tCur; rPrev = rCur;
            }

            if (bestAlpha > 0.003) {
                vec3 fCol;
                float filTone = hash11(seedId * 3.7 + float(f) * 1.9);
                float lumenWarm = (uLightMode == 3) ? 0.90 : 0.45;
                if (uRenderMode == 3) {
                    float ring = smoothstep(0.18, 0.0, abs(bestM2 - 1.0)) + 0.6 * smoothstep(0.24, 0.0, abs(bestM2 - 4.0));
                    vec3 anisoCol = mix(vec3(0.25, 0.65, 1.0), vec3(1.0, 0.55, 0.18), clamp((bestAniso - 1.0) / 8.0, 0.0, 1.0));
                    fCol = anisoCol * (0.45 + 0.55 * exp(-0.5 * bestM2)) + vec3(1.0) * ring;
                } else if (isGray) {
                    float lum = shadeFilamentGray(bestTan, V, rig.keyDir, dot(rig.keyCol, vec3(0.299, 0.587, 0.114)), 0.96)
                              + shadeFilamentGray(bestTan, V, rig.fillDir, dot(rig.fillCol, vec3(0.299, 0.587, 0.114)), 0.95)
                              + shadeFilamentGray(bestTan, V, rig.rimDir, dot(rig.rimCol, vec3(0.299, 0.587, 0.114)), 0.98);
                    fCol = vec3(lum);
                } else {
                    fCol = shadeFilament(bestTan, V, rig.keyDir,  rig.keyCol,  0.96, 0.6 + 0.4 * filTone, lumenWarm)
                         + shadeFilament(bestTan, V, rig.fillDir, rig.fillCol, 0.95, 0.6 + 0.4 * filTone, lumenWarm)
                         + shadeFilament(bestTan, V, rig.rimDir,  rig.rimCol,  0.98, 0.6 + 0.4 * filTone, lumenWarm);
                }
                if(!isGray && uRenderMode!=3){
                    vec3 rel=bestPos-headC;
                    float sun=smoothstep(-.15,.24,dot(rel,vec3(.69,.75,-.25)));
                    fCol*=mix(vec3(.30,.36,.43),vec3(1.55,1.38,1.12),sun)*(.52+.74*filTone);
                }
                insertDepthHit(tArr, aArr, cArr, hitCount, bestT, bestAlpha, fCol);
            }
        }
    }

    // 6. Front-to-Back Alpha Compositing
    vec3 accumCol = vec3(0.0);
    float accumAlpha = 0.0;
    for (int k = 0; k < MAX_HITS; k++) {
        if (k >= hitCount) break;
        float w = aArr[k] * (1.0 - accumAlpha);
        accumCol += cArr[k] * w;
        accumAlpha = clamp(accumAlpha + w, 0.0, 1.0);
        if (accumAlpha > 0.992) break;
    }

    float totalOpacity = (solidType >= 1 && solidType <= 3) || solidType >= 11
                       ? max(accumAlpha, 1.0)
                       : accumAlpha;

    if (uRenderMode == 2) {
        return vec4(vec3(clamp(accumAlpha, 0.0, 1.0)), clamp(totalOpacity, 0.0, 1.0));
    }

    vec3 col = baseCol * (1.0 - accumAlpha) + accumCol;
    return vec4(col, clamp(accumAlpha, 0.0, 1.0));
}

// -----------------------------------------------------------------------------
// Main Entry Point
// -----------------------------------------------------------------------------
void main() {
    float phase = getLoopPhase(uTime);
    vec3 col = vec3(0.0);

    if (uSupersample >= 1) {
        vec2 offsets[4];
        offsets[0] = vec2(-0.375, -0.125);
        offsets[1] = vec2( 0.125, -0.375);
        offsets[2] = vec2( 0.375,  0.125);
        offsets[3] = vec2(-0.125,  0.375);
        for (int s = 0; s < 4; s++) {
            col += evaluateSample(gl_FragCoord.xy + offsets[s], phase).rgb;
        }
        col *= 0.25;
    } else {
        col = evaluateSample(gl_FragCoord.xy, phase).rgb;
    }

    if (uRenderMode == 2) {
        fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
        return;
    }

    if (uRenderMode == 3) {
        col = pow(clamp(col, 0.0, 1.0), vec3(1.0 / 2.2));
        fragColor = vec4(col, 1.0);
        return;
    }

    if (uLightMode == 1) {
        float lum = acesToneMapScalar(max(col.r, 0.0));
        lum = max(lum, 0.002);
        lum = pow(lum, 1.0 / 2.2);
        float dither = (hash12(gl_FragCoord.xy) + hash12(gl_FragCoord.xy + 19.3) - 1.0) / 255.0;
        lum = clamp(lum + dither, 0.0, 1.0);
        fragColor = vec4(vec3(lum), 1.0);
        return;
    }

    col = acesToneMap(max(col, 0.0));
    col = max(col, vec3(0.002));
    col = pow(col, vec3(1.0 / 2.2));
    float dither = (hash12(gl_FragCoord.xy) + hash12(gl_FragCoord.xy + 19.3) - 1.0) / 255.0;
    col = clamp(col + dither, 0.0, 1.0);
    fragColor = vec4(col, 1.0);
}
