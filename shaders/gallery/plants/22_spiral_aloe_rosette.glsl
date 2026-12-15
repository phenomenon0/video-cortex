#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-22-spiral-aloe-rosette
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic tone mapping curve adapted from Krzysztof Narkowicz (CC0 or MIT).
// Smooth min/max, 2D triangle, round cone, tetrahedral SDF normals, and soft shadows adapted from Inigo Quilez (MIT).
// GGX microfacet specular and Schlick Fresnel after Trowbridge-Reitz / Walter et al. / Schlick.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// Spiral aloe | a three-second arc of light across the crown.
// uOpen splays the ranks. uCamMode 1 inspects the heart.
// Light modes 0 alpine, 1 gray, 2 grazing, 3 transmitted.
uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const int NUM_ARMS  = 5;
const int NUM_RANKS = 15;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins Hash without Sine)
// -----------------------------------------------------------------------------
float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Helpers (adapted from Inigo Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdTriangle2D(vec2 p, vec2 p0, vec2 p1, vec2 p2) {
    vec2 e0 = p1 - p0;
    vec2 e1 = p2 - p1;
    vec2 e2 = p0 - p2;
    vec2 v0 = p - p0;
    vec2 v1 = p - p1;
    vec2 v2 = p - p2;
    vec2 pq0 = v0 - e0 * clamp(dot(v0, e0) / max(dot(e0, e0), 1e-8), 0.0, 1.0);
    vec2 pq1 = v1 - e1 * clamp(dot(v1, e1) / max(dot(e1, e1), 1e-8), 0.0, 1.0);
    vec2 pq2 = v2 - e2 * clamp(dot(v2, e2) / max(dot(e2, e2), 1e-8), 0.0, 1.0);
    float s = sign(e0.x * e2.y - e0.y * e2.x);
    vec2 d = min(min(
        vec2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
        vec2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
        vec2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
    return -sqrt(d.x) * sign(d.y);
}

float sdRoundCone(vec3 p, vec3 a, vec3 b, float r1, float r2) {
    vec3  ba = b - a;
    float l2 = dot(ba, ba);
    float rr = r1 - r2;
    float a2 = l2 - rr * rr;
    float il2 = 1.0 / max(l2, 1e-8);
    vec3 pa = p - a;
    float y = dot(pa, ba);
    float z = y - l2;
    vec3 x = pa * l2 - ba * y;
    float x2 = dot(x, x);
    float y2 = y * y * l2;
    float z2 = z * z * l2;
    float k = sign(rr) * rr * rr * x2;
    if (sign(z) * a2 * z2 > k) return sqrt(x2 + z2) * il2 - r2;
    if (sign(y) * a2 * y2 < k) return sqrt(x2 + y2) * il2 - r1;
    return (sqrt(x2 * a2 * il2) + y * rr) * il2 - r1;
}

// -----------------------------------------------------------------------------
// Scene Surface Info & Motion Parameters
// -----------------------------------------------------------------------------
struct HitInfo {
    bool  hit;
    float t;
    bool  isGround;
    int   matId;     // 0=ground, 1=leaf, 2=tooth, 3=apical spine
    float rankU;     // normalized rank [0..1]
    float sCoord;    // normalized along leaf [0..1]
    float uLat;      // normalized lateral coordinate [0..1]
    float edgeMask;  // proximity to leaf lateral margin
    float keelMask;  // proximity to abaxial keel ridge
    float leafHash;  // per-leaf organic variation seed [0..1]
    float toothMask; // blend factor to cartilaginous tooth
    float toothTone; // pale ivory vs warm horn-amber tooth tint [0..1]
    float spineMask; // blend factor to dark apical spine
};

float sdBasaltGround(vec3 p){return p.y+.032;}
// Computes morphological parameters for rank m in [0..14]
void getRankParams(
    int m, float openAmt, float breath,
    out float r0, out float y0, out float L,
    out float pitch, out float yawOff, out float roll,
    out float wMax, out float keelMax, out float archAmt, out float chiralBend
) {
    float u = float(m) / float(NUM_RANKS - 1);
    float uPow125 = pow(max(u, 1e-6), 1.25);
    float uPow082 = pow(max(u, 1e-6), 0.82);
    float pitchProgress = pow(max(u, 1e-6), 0.69);

    // Base attachment expands along logarithmic spiral (slightly tighter outer reach at uOpen=1.0)
    r0 = 0.013 + (0.288 + 0.050 * openAmt) * uPow125;
    y0 = 0.170 - 0.105 * pow(max(u, 1e-6), 0.88) - 0.005 * openAmt * u;

    // Stocky, fleshy deltoid-lanceolate Aloe polyphylla blade proportions
    L = 0.15 + 0.636 * pow(max(u, 1e-6), 0.66);

    // Smooth pitch progression from steep central meristem to spreading outer whorl
    // Inner/mid ranks splay more under uOpen so ranks never collide and outer tips stay framed
    float breathFlex = breath * (0.020 + 0.048 * uPow082);
    float openSplay  = openAmt * mix(0.26, 0.085, pitchProgress);
    pitch = mix(1.46, 0.26, pitchProgress) - openSplay - breathFlex;
    pitch = max(pitch, 0.215);

    // Chiral yaw & blade roll aligned WITH the counter-clockwise 5-arm spiral
    yawOff = 0.24 + 0.065 * u + 0.025 * breath * u;
    roll   = 0.24 + 0.07 * u - 0.02 * openAmt;

    // Chunky, succulent blade width & deep V-keel
    wMax    = 0.038 + 0.151 * uPow082;
    keelMax = 0.019 + 0.073 * uPow082;

    // Cupped inward boat-arch & chiral spiral sweep aligned with +tanDir
    archAmt    = mix(0.12, 0.015, u) - 0.04 * openAmt;
    chiralBend = mix(0.045, 0.125, u);
}

// Evaluates exact SDF and local shading attributes for a single leaf (k, m)
float sdLeafSingle(
    vec3 p, int k, int m, float theta,
    float r0, float y0, float L,
    float pitch, float yawOff, float roll,
    float wMax, float keelMax, float archAmt, float chiralBend,
    out float outS, out float outULat, out float outEdge, out float outKeel,
    out float outLeafHash, out float outTooth, out float outToothTone, out float outSpine
) {
    float u = float(m) / float(NUM_RANKS - 1);
    float leafHash = hash12(vec2(float(k) * 3.17 + 1.1, float(m) * 5.43 + 2.7));
    float leafSeed = float(k) * 17.31 + float(m) * 7.83;
    outLeafHash = leafHash;

    float habit = leafHash-.5;
    float drift = hash12(vec2(leafSeed,2.3))-.5;
    L *= 1.+.116*habit;
    pitch += .079*drift;
    roll += .10*habit;
    chiralBend += .068*drift;
    archAmt+=.058*habit;
    wMax*=1.+.09*drift;
    float ct = cos(theta);
    float st = sin(theta);
    vec3 basePos = vec3(ct * r0, y0, st * r0);

    vec3 rad = vec3(ct, 0.0, st);
    vec3 tanDir = vec3(-st, 0.0, ct);

    float cy = cos(yawOff);
    float sy = sin(yawOff);
    vec3 horizDir = cy * rad + sy * tanDir;

    float cp = cos(pitch);
    float sp = sin(pitch);
    vec3 fwd = normalize(cp * horizDir + sp * vec3(0.0, 1.0, 0.0));
    // Right-handed frame where side0 aligns with +tanDir (spiral direction) and up0 points adaxially upward
    vec3 side0 = normalize(cross(fwd, vec3(0.0, 1.0, 0.0)));
    vec3 up0 = cross(side0, fwd);

    float cr = cos(roll);
    float sr = sin(roll);
    vec3 side = cr * side0 + sr * up0;
    vec3 up   = -sr * side0 + cr * up0;

    vec3 q = p - basePos;
    vec3 lp = vec3(dot(q, side), dot(q, up), dot(q, fwd));

    float lz = lp.z;
    float s = clamp(lz / L, 0.0, 1.0);
    outS = s;

    // Upward boat-arch & smooth chiral sweep curving WITH the spiral arm
    float ly = lp.y - L * (archAmt * s * s + (.022+.048*drift)*s*s*s*s*s);
    float lx = lp.x - L * chiralBend * s * s;

    // Per-leaf & per-side tooth spacing + phase for organic margin scalloping
    float sideSign = (lx < 0.0) ? -1.0 : 1.0;
    float sideSeed = (lx < 0.0) ? 11.4 : 27.9;
    float toothPitch = mix(0.030, 0.052, u) * (0.88 + 0.24 * leafHash);
    float zPhase = (hash12(vec2(leafSeed, sideSeed)) - 0.5) * 0.65 * toothPitch;
    float zBase = lz + zPhase;
    float toothRegion = smoothstep(0.14, 0.24, s) * (1.0 - smoothstep(0.83, 0.92, s));

    // Broad fleshy succulent blade tapering smoothly to a needle-sharp apical spine
    float baseFlare = mix(0.88, 1.05, smoothstep(0.0, 0.24, s));
    float taper = pow(max(1.0 - smoothstep(0.27, 0.99, s), 0.0), 0.72);
    float tipCore = 0.0020 * (1.0 - 0.68 * smoothstep(0.94, 1.0, s));

    // Gentle organic margin scalloping: fleshy collar around each tooth base, subtle inward bay between
    float collarWave = cos(TAU * (zBase / toothPitch));
    float longWave = sin(s * 11.5 + leafSeed);
    float marginScallop = (0.0022 * collarWave + 0.0036 * longWave) * toothRegion * mix(0.35, 1.0, u);

    float w = max(wMax * baseFlare * taper + tipCore + marginScallop, 0.0012);
    float keel = keelMax * mix(0.84, 1.04, smoothstep(0.0, 0.22, s)) * pow(max(1.0 - smoothstep(0.25, 0.99, s), 0.0), 0.80) + tipCore;

    // Plump succulent edge rounding & channeled adaxial trough
    float rRound = mix(0.0032, 0.009, u) * (1.0 - 0.82 * smoothstep(0.76, 0.96, s)) + 0.0006;
    float cup = mix(0.006, 0.028, u) * smoothstep(0.05, 0.25, s) * (1.0 - smoothstep(0.74, 0.94, s));

    float uLat = clamp(abs(lx) / max(w, 0.006), 0.0, 1.0);
    outULat = uLat;
    float adaxW = smoothstep(-0.45 * keel, 0.35 * rRound, ly);
    vec2 cp2 = vec2(lx, ly + cup * (1.0 - uLat * uLat) * adaxW);

    // Subtle asymmetric deltoid V-keel triangle
    float keelSkew = 0.08 * w;
    float dTri = sdTriangle2D(cp2, vec2(-w, 0.0), vec2(w, 0.0), vec2(keelSkew, -keel));
    float dCross = dTri - rRound;

    float dLong = max(-lz - 0.015, lz - L);
    float dBlade = length(max(vec2(dCross, dLong), 0.0)) + min(max(dCross, dLong), 0.0);

    // Varied antrorse cartilaginous marginal teeth (evaluated across 2 nearest cells for C0 continuity)
    outTooth = 0.0;
    outToothTone = u * 0.45;
    float dLeaf = dBlade;
    if (dBlade < 0.038 && s > 0.13 && s < 0.925 && abs(ly) < 0.034) {
        float marginX = w + rRound * 0.65;
        float xEdge = abs(lx) - marginX;

        float zIdx0 = floor(zBase / toothPitch + 0.5);
        float zRem0 = zBase - zIdx0 * toothPitch;
        float nOff = (zRem0 < 0.0) ? -1.0 : 1.0;

        float dTeeth = 1e5;
        float bestTone = u * 0.45;
        for (int tc = 0; tc < 2; tc++) {
            float zIdx = zIdx0 + (tc == 0 ? 0.0 : nOff);
            float hPos = hash12(vec2(zIdx + leafSeed * 1.37, sideSeed + float(m)));
            float hSz  = hash12(vec2(zIdx * 2.71 + 4.3, leafSeed + sideSeed));
            float hClr = hash12(vec2(zIdx * 1.93 + 8.1, sideSeed * 0.5 + float(k)));

            // Occasional smaller intermediate denticles (~18% small, ~8% vestigial nubs)
            float sizeMod = (hSz < 0.09) ? 0.38 : ((hSz < 0.27) ? 0.66 : mix(0.86, 1.24, hSz));
            float zJitter = (hPos - 0.5) * 0.24 * toothPitch;
            float zCell = (zBase - zIdx * toothPitch) - zJitter;

            // Stronger hooked spines on mature outer leaves, softer finer teeth on inner juvenile blades
            float tLen = mix(0.0036, 0.016, pow(max(u, 1e-6), 0.78)) * toothRegion * sizeMod;
            float tRad = mix(0.0021, 0.0065, u) * toothRegion * mix(0.65, 1.08, sizeMod);
            float hook = mix(0.45, 0.68, u);

            float dT = sdRoundCone(
                vec3(xEdge, ly, zCell),
                vec3(-0.0025, 0.0, -0.001),
                vec3(tLen, 0.0018 * (0.5 + u), hook * tLen),
                tRad,
                0.00065
            );
            if (dT < dTeeth) {
                dTeeth = dT;
                bestTone = mix(0.15, 0.85, hClr) * mix(0.35, 1.0, u);
            }
        }
        dLeaf = smin(dBlade, dTeeth, 0.0022);
        outTooth = (1.-smoothstep(-.0008,.0032,dTeeth-dBlade));
        outToothTone = bestTone;
    }

    // 2-4 subtle dorsal keel spines along the upper abaxial V-keel near apex on outer/mid leaves
    if (u > 0.24 && dBlade < 0.032 && s > 0.54 && s < 0.90 && ly < -0.25 * keel) {
        float keelRegion = smoothstep(0.55, 0.64, s) * (1.0 - smoothstep(0.82, 0.89, s)) * smoothstep(0.24, 0.45, u);
        float kPitch = mix(0.052, 0.078, leafHash);
        float kzBase = lz - (0.56 + 0.08 * leafHash) * L;
        float kIdx0 = floor(kzBase / kPitch + 0.5);
        float kzRem = kzBase - kIdx0 * kPitch;
        float kOff = (kzRem < 0.0) ? -1.0 : 1.0;

        float dKeelSpines = 1e5;
        for (int kc = 0; kc < 2; kc++) {
            float kIdx = kIdx0 + (kc == 0 ? 0.0 : kOff);
            float hK = hash12(vec2(kIdx * 4.13 + 1.9, leafSeed));
            if (hK > 0.16) {
                float kzCell = kzBase - kIdx * kPitch - (hK - 0.5) * 0.18 * kPitch;
                float kLen = mix(0.008, 0.014, u) * keelRegion * mix(0.75, 1.15, hK);
                float kRad = mix(0.0036, 0.0054, u) * keelRegion;
                float yKeelEdge = -(ly + keel + rRound * 0.68);
                float dKS = sdRoundCone(
                    vec3(lx - keelSkew, yKeelEdge, kzCell),
                    vec3(0.0, -0.0022, -0.001),
                    vec3(0.0, kLen, 0.52 * kLen),
                    kRad,
                    0.0007
                );
                dKeelSpines = min(dKeelSpines, dKS);
            }
        }
        if (dKeelSpines < 1e4) {
            dLeaf = smin(dLeaf, dKeelSpines, 0.0020);
            float kMask = (1.-smoothstep(-.0008,.003,dKeelSpines-dBlade));
            if (kMask > outTooth) {
                outTooth = kMask;
                outToothTone = mix(0.55, 0.95, u);
            }
        }
    }

    // Varied cartilaginous rim: thicker collar around tooth bases, thinner/blended between teeth
    float toothCollar = pow(max(0.5 + 0.5 * collarWave, 0.0), 1.6) * toothRegion;
    float edgeStart = mix(0.954, 0.89, toothCollar) + 0.008 * sin(s * 17.0 + leafSeed);
    outEdge  = smoothstep(edgeStart, 0.988, uLat) * (1.0 - smoothstep(0.90, 0.97, s));
    outKeel  = (1.0 - smoothstep(0.0, 0.34, abs(lx - keelSkew) / max(w, 0.01))) * (1.-smoothstep(-.32*keel,.04,ly));

    // Subtle per-leaf variation in apical dark-mahogany spine extent
    float spineStart = 0.923 + 0.034 * (leafHash - 0.5);
    outSpine = smoothstep(spineStart, spineStart + 0.046, s);

    return dLeaf;
}

// Evaluates full scene SDF (basalt scree + central meristem core + 5-arm rosette)
float mapScene(vec3 p, float openAmt, float breath, float baseSwirl, out HitInfo info) {
    info.hit = false;
    info.t = 0.0;
    info.isGround = false;
    info.matId = 0;
    info.rankU = 0.0;
    info.sCoord = 0.0;
    info.uLat = 0.0;
    info.edgeMask = 0.0;
    info.keelMask = 0.0;
    info.leafHash = 0.0;
    info.toothMask = 0.0;
    info.toothTone = 0.0;
    info.spineMask = 0.0;

    float dGround = sdBasaltGround(p);
    float dMin = dGround;

    // Tight outer bounding cylinder skip for the 5-arm rosette
    float rXZ = length(p.xz);
    float dRosetteBound = max(rXZ - (1.28 + 0.14 * openAmt), max(p.y - 0.85, -0.08 - p.y));
    if (dRosetteBound >= dMin) {
        info.isGround = true;
        return dMin;
    }

    // Compact fleshy central stem / meristem heart preventing empty center gaps when splayed
    float dCore = length(vec2(rXZ*(.54-.075*openAmt),p.y+.009))-.187;
    bool hitPlant = false;
    float bestS = 0.0, bestULat = 0.0, bestEdge = 0.0, bestKeel = 0.0;
    float bestTooth = 0.0, bestTone = 0.0, bestSpine = 0.0;
    float bestU = 0.0, bestHash = 0.0;

    if (dCore < dMin) {
        dMin = dCore;
        hitPlant = true;
        bestU = 0.0;
        bestS = 0.05;
    }

    const float armTwist = 0.19;

    for (int m = 0; m < NUM_RANKS; m++) {
        float r0, y0, L, pitch, yawOff, roll, wMax, keelMax, archAmt, chiralBend;
        getRankParams(m, openAmt, breath, r0, y0, L, pitch, yawOff, roll, wMax, keelMax, archAmt, chiralBend);

        float cp = cos(pitch);
        float sp = sin(pitch);
        float rTip = r0 + L * cp;
        float yTip = y0 + L * sp + L * archAmt;

        float pad = wMax + 0.065;
        float rMinRing = max(0.0, min(r0, rTip) - pad);
        float rMaxRing = max(r0, rTip) + pad;
        float yMinRing = min(y0, yTip) - keelMax - pad;
        float yMaxRing = max(y0, yTip) + pad;

        float dr = max(rMinRing - rXZ, rXZ - rMaxRing);
        float dy = max(yMinRing - p.y, p.y - yMaxRing);
        float dRing = length(max(vec2(dr, dy), 0.0));
        if (dRing >= dMin) continue;

        float rMid = r0 + 0.48 * L * cp;
        float yMid = y0 + 0.48 * L * sp + 0.25 * L * archAmt;
        float armBoundR = 0.55 * L + wMax + 0.075;

        for (int k = 0; k < NUM_ARMS; k++) {
            float theta = float(k) * (TAU / float(NUM_ARMS)) + float(m) * armTwist + .19*log(1.+float(m)) + .025*sin(float(k)*7.+float(m)*3.) + baseSwirl;
            float thMid = theta + yawOff * 0.45 + chiralBend * 0.35;
            vec3 cMid = vec3(cos(thMid) * rMid, yMid, sin(thMid) * rMid);
            float dArmSphere = length(p - cMid) - armBoundR;
            if (dArmSphere >= dMin) continue;

            float sLoc, uLatLoc, edgeLoc, keelLoc, hashLoc, toothLoc, toneLoc, spineLoc;
            float dLeaf = sdLeafSingle(
                p, k, m, theta,
                r0, y0, L, pitch, yawOff, roll, wMax, keelMax, archAmt, chiralBend,
                sLoc, uLatLoc, edgeLoc, keelLoc, hashLoc, toothLoc, toneLoc, spineLoc
            );

            if (dLeaf < dMin) {
                dMin = dLeaf;
                hitPlant = true;
                bestU = float(m) / float(NUM_RANKS - 1);
                bestHash = hashLoc;
                bestS = sLoc;
                bestULat = uLatLoc;
                bestEdge = edgeLoc;
                bestKeel = keelLoc;
                bestTooth = toothLoc;
                bestTone = toneLoc;
                bestSpine = spineLoc;
            }
        }
    }

    if (hitPlant) {
        info.isGround = false;
        info.rankU = bestU;
        info.leafHash = bestHash;
        info.sCoord = bestS;
        info.uLat = bestULat;
        info.edgeMask = bestEdge;
        info.keelMask = bestKeel;
        info.toothMask = bestTooth;
        info.toothTone = bestTone;
        info.spineMask = bestSpine;
        if (bestSpine > 0.55) {
            info.matId = 3;
        } else if (bestTooth > 0.5) {
            info.matId = 2;
        } else {
            info.matId = 1;
        }
    } else {
        info.isGround = true;
        info.matId = 0;
    }

    return dMin;
}

float mapDist(vec3 p, float openAmt, float breath, float baseSwirl) {
    HitInfo dummy;
    return mapScene(p, openAmt, breath, baseSwirl, dummy);
}

// -----------------------------------------------------------------------------
// Raymarching, Tetrahedral Normals & Clearance-to-Travel Soft Shadows
// -----------------------------------------------------------------------------
HitInfo raymarchScene(vec3 ro, vec3 rd, float openAmt, float breath, float baseSwirl) {
    HitInfo info;
    info.hit = false;
    info.t = 0.0;
    info.isGround = false;
    info.matId = 0;

    float t = max(.0,(ro.y-.75)/(-rd.y));
    const float tMax = 14.0;
    const float hitEps = 0.00044;
    float prevT = t;

    for (int i = 0; i < 230; i++) {
        vec3 p = ro + rd * t;
        float d = mapDist(p, openAmt, breath, baseSwirl);

        if (d < 0.0) {
            float lo = prevT;
            float hi = t;
            for (int b = 0; b < 5; b++) {
                float mid = 0.5 * (lo + hi);
                float dm = mapDist(ro + rd * mid, openAmt, breath, baseSwirl);
                if (dm < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            mapScene(ro + rd * t, openAmt, breath, baseSwirl, info);
            info.hit = true;
            info.t = t;
            return info;
        }

        if (d < hitEps) {
            mapScene(p, openAmt, breath, baseSwirl, info);
            info.hit = true;
            info.t = t;
            return info;
        }

        if (t > tMax) break;

        prevT = t;
        float stepSize = max(d * 0.55, 0.00017);
        t += stepSize;
    }
    return info;
}

// Unit-sign tetrahedral SDF normals (Inigo Quilez)
vec3 calcNormal(vec3 p, float openAmt, float breath, float baseSwirl) {
    const float h = 0.00048;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * h, openAmt, breath, baseSwirl) +
        k.yyx * mapDist(p + k.yyx * h, openAmt, breath, baseSwirl) +
        k.yxy * mapDist(p + k.yxy * h, openAmt, breath, baseSwirl) +
        k.xxx * mapDist(p + k.xxx * h, openAmt, breath, baseSwirl)
    );
}

// Clearance-to-travel soft shadow (res = min(res, k*h/t)), no ph banding
float calcSoftShadow(vec3 p, vec3 N, vec3 L, float k, float openAmt, float breath, float baseSwirl) {
    vec3 ro = p + N * 0.005;
    float res = 1.0;
    float t = 0.009;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + L * t, openAmt, breath, baseSwirl);
        if (h < 0.0006) return 0.0;
        res = min(res, k * h / t);
        t += max(h * 0.65, 0.006);
        if (t > 3.6) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 N, float openAmt, float breath, float baseSwirl) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.018 + 0.065 * float(i);
        float d = mapDist(p + N * h, openAmt, breath, baseSwirl);
        occ += sat(1.-d/h)*sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 0.36 * occ, 0.14, 1.0);
}

// -----------------------------------------------------------------------------
// PBR Lighting, Epicuticular Wax Bloom, Beer-Lambert SSS & Alpine Atmosphere
// -----------------------------------------------------------------------------
float D_GGX(float ndh, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / max(PI * denom * denom, 1e-6);
}

float G_SmithGGX(float ndv, float ndl, float rough) {
    float r = rough + 1.0;
    float k = (r * r) * 0.125;
    float gv = ndv / max(ndv * (1.0 - k) + k, 1e-5);
    float gl = ndl / max(ndl * (1.0 - k) + k, 1e-5);
    return gv * gl;
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
    float x = sat(1.0 - cosTheta);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 alpineSkyEnv(vec3 rd, int lightMode) {
    if (lightMode == 1) {
        float h = sat(rd.y * 0.5 + 0.5);
        return mix(vec3(0.18), vec3(0.32), h);
    }
    float y = sat(rd.y * 0.85 + 0.15);
    vec3 horizon = vec3(0.45, 0.44, 0.41);
    vec3 zenith  = vec3(0.18, 0.26, 0.37);
    if (lightMode == 2) {
        horizon = vec3(0.48, 0.37, 0.29);
        zenith  = vec3(0.15, 0.21, 0.33);
    } else if (lightMode == 3) {
        horizon = vec3(0.42, 0.35, 0.28);
        zenith  = vec3(0.13, 0.18, 0.28);
    }
    vec3 sky = mix(horizon, zenith, pow(max(y, 1e-6), 0.72));
    float mist = exp(-abs(rd.y) * 9.5) * 0.10;
    return sky + vec3(0.42, 0.39, 0.35) * mist;
}

// Fracture faces intersect the matrix at three scales.
vec3 shard(vec2 x){
    vec3 top=vec3(0);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 id=floor(x)+vec2(i,j);
        vec2 q=x-id-.16-.68*hash22(id);
        vec2 seed=hash22(id+34.);
        float a=seed.x*TAU;
        q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
        float d=max(max(abs(q.x),abs(q.y)*1.38),abs(q.x+.85*q.y)*.86);
        float h=min((.14+.41*seed.y-d)*1.24,.08+.13*seed.y+dot(q,hash22(id+9.)-.5)*.45);
        if(h>top.x)top=vec3(h,hash12(id+89.),smoothstep(0.,.15,h));
    }
    return top;
}
vec3 bed(vec2 x){
    vec2 p=x+.024*vec2(fbm2(x*12.),fbm2(x*16.+16.));
    vec3 a=shard(p*4.3),b=shard(p*11.7+8.),c=shard(p*32.);
    a.x/=4.3;b.x/=11.7;c.x/=32.;
    vec3 r=a.x>b.x?a:b;
    r=r.x>c.x?r:c;
    r.x+=.004*fbm2(x*71.);
    return r;
}
vec3 shadeScene(
    vec3 p, vec3 N, vec3 V, HitInfo info,
    float openAmt, float breath, float baseSwirl
) {
    bool isGray = (uLightMode == 1);

    float arc=TAU*fract(uTime/3.)-2.51;
    float az=.75+.84*sin(arc);
    float elevation=.82+.3*cos(arc);
    if(uLightMode==2)elevation=.23+.09*cos(arc);
    if(uLightMode==3){az=1.7+.55*sin(arc);elevation=.36+.14*cos(arc);}
    vec3 Lkey=normalize(vec3(-cos(az),elevation,-sin(az)));
    vec3 sunCol=uLightMode>=2?vec3(4.9,3.2,1.85):vec3(3.8,3.52,2.84);
    vec3 skyFillCol=vec3(.33,.43,.54);
    vec3 groundBounceCol=vec3(.135,.13,.083);
    vec3 Lfill=normalize(vec3(.55,.65,-.45));
    float ao=calcAO(p,N,openAmt,breath,baseSwirl);
    float sh=calcSoftShadow(p,N,Lkey,5.,openAmt,breath,baseSwirl);

    vec3 albedo;
    float rough;
    vec3 F0 = vec3(0.032);
    float waxWeight = 0.0;
    float sssWeight = 0.0;
    vec3 sssTint = vec3(0.40, 0.76, 0.24);

    if (info.isGround) {
        vec2 x=p.xz;
        vec3 rock=bed(x);
        float h=rock.x;
        float horizon=0.;
        for(int i=1;i<=6;i++){
            float stepLen=.004*float(i*i);
            horizon=max(horizon,(bed(x+stepLen*Lkey.xz).x-h)/stepLen);
        }
        sh*=1.-.85*smoothstep(Lkey.y-.21,Lkey.y+.23,horizon);
        N=normalize(vec3(h-bed(x+vec2(.002,0)).x,.003,h-bed(x+vec2(0,.002)).x));
        float fleck=fbm2(x*98.);
        albedo=mix(vec3(.032,.033,.037),vec3(.132,.091,.062),rock.y);
        albedo*= (.22+.69*fleck)*(.35+.64*rock.z);
        ao*=.25+.75*smoothstep(.5,1.32,length(x));
        rough=.87;
    } else {
        // Botanical Aloe polyphylla succulent surface
        float u = info.rankU;
        float s = info.sCoord;
        float lh = info.leafHash;

        float waxNoise = fbm2(p.xz * 15.0 + vec2(lh * 19.7, s * 6.5));
        float fineEpidermis = noise3(p * 48.0);
        // Subtle longitudinal succulent vascular striae along each blade
        vec2 skin=vec2(info.uLat*(.92-.4*s),s)+lh*21.;
        float striae = noise2(skin*vec2(44.,5.));
        float pore=noise3(p*291.);
        float dust=fbm2(skin*vec2(35.,49.));
        N=normalize(N+.046*(vec3(pore,dust,fineEpidermis)-.5));
        float waxRub = smoothstep(0.24, 0.80, waxNoise + 0.14 * (lh - 0.5))
                     * (1.0 - 0.55 * info.keelMask) * (1.0 - info.spineMask);

        // Richer emerald/glaucous-sage gradient with subtle per-leaf organic hue variation
        vec3 meristemChartreuse = vec3(.34,.44,.049);
        vec3 glaucousEmerald    = vec3(.08,.198,.048) * mix(0.92, 1.08, lh);
        vec3 glaucousSageBlue   = vec3(.056,.139,.099) * mix(0.94, 1.08, 1.0 - lh);
        vec3 basalSheath        = vec3(0.52, 0.60, 0.32);

        vec3 bladeBase = mix(meristemChartreuse, glaucousEmerald, smoothstep(0.10, 0.51, u));
        bladeBase = mix(bladeBase, glaucousSageBlue, smoothstep(0.24, 0.82, s) * smoothstep(0.23, 0.84, u));
        bladeBase *= (.64+.19*striae+.33*dust+.20*pore);

        // Pale fleshy basal sheath revealed when uOpen splays the rosette
        float sheathZone = (1.0 - smoothstep(0.03, 0.22, s)) * (0.45 + 0.55 * openAmt);
        bladeBase = mix(bladeBase, basalSheath, sheathZone * 0.69);

        // Powdery epicuticular wax bloom mottling + subtle russet-bronze tip blush
        bladeBase = mix(bladeBase, vec3(0.22, 0.38, 0.35), waxRub * .15);
        float tipBlush = smoothstep(0.81 + 0.03 * (lh - 0.5), 0.94, s) * (1.0 - info.spineMask);
        bladeBase = mix(bladeBase, vec3(.285,.104,.036), tipBlush * (.38+.43*lh));

        // Varied cartilaginous rim & ivory-to-horn-amber marginal/keel teeth
        vec3 marginCartilage = mix(vec3(0.54, 0.58, 0.42), vec3(0.66, 0.64, 0.46), info.toothTone);
        vec3 toothIvory      = mix(vec3(0.80, 0.77, 0.60), vec3(0.64, 0.48, 0.26), info.toothTone);
        bladeBase = mix(bladeBase, marginCartilage, info.edgeMask * .32);
        bladeBase = mix(bladeBase, toothIvory, info.toothMask);

        // Glossy dark mahogany-obsidian apical spine
        vec3 spineDark = vec3(0.048, 0.022, 0.014);
        float freckle=smoothstep(.74,.86,noise3(p*100.)+.12*(pore-.5))*smoothstep(.42,.93,s+lh*.17);
        bladeBase=mix(bladeBase,vec3(.19,.083,.022),freckle*.36*u);
        albedo = mix(bladeBase, spineDark, info.spineMask);

        rough = mix(0.45, 0.57, waxRub) - 0.08 * info.keelMask + 0.04 * fineEpidermis + 0.02 * (striae - 0.5);
        rough = mix(rough, 0.32, info.toothMask);
        rough = mix(rough, 0.19, info.spineMask);
        rough = clamp(rough, 0.16, 0.72);

        F0 = mix(vec3(0.032), vec3(0.050), info.spineMask);
        waxWeight = (1.0 - info.spineMask) * (1.0 - 0.75 * info.toothMask) * (0.45 + 0.55 * waxRub);
        sssWeight = (1.0 - info.spineMask) * mix(0.30, 0.95, max(info.edgeMask, 1.0 - smoothstep(0.0, 0.38, u)));
        sssTint   = mix(vec3(0.32, 0.76, 0.22), vec3(0.62, 0.86, 0.28), 1.0 - u);
    }

    if (isGray) {
        albedo = info.isGround ? vec3(0.09) : vec3(0.26);
        rough = info.isGround ? 0.78 : 0.48;
        waxWeight = 0.0;
        sssWeight = 0.0;
        F0 = vec3(0.035);
    }

    float ndv = max(dot(N, V), 1e-4);
    float ndl = max(dot(N, Lkey), 0.0);
    vec3 H = normalize(Lkey + V);
    float ndh = max(dot(N, H), 0.0);
    float vdh = max(dot(V, H), 0.0);

    vec3 F = fresnelSchlick(vdh, F0);
    float D = D_GGX(ndh, rough);
    float G = G_SmithGGX(ndv, ndl, rough);
    vec3 spec = (D * G * F) / max(4.0 * ndv * ndl, 1e-4);
    vec3 kD = (vec3(1.0) - F);

    vec3 col = (kD * albedo / PI + spec) * sunCol * ndl * sh;

    // Secondary cool sky fill
    float ndlFill = max(dot(N, Lfill), 0.0);
    vec3 Hfill = normalize(Lfill + V);
    vec3 Ffill = fresnelSchlick(max(dot(V, Hfill), 0.0), F0);
    float Dfill = D_GGX(max(dot(N, Hfill), 0.0), max(rough, 0.35));
    col += (albedo / PI + 0.35 * Dfill * Ffill) * skyFillCol * 0.55 * ndlFill * ao;

    // Hemisphere ambient
    float hemi = 0.5 + 0.5 * N.y;
    vec3 ambLight = mix(groundBounceCol, skyFillCol * 0.72, hemi);
    col += albedo * ambLight * ao;

    // Powdery epicuticular wax Fresnel sheen
    if (!isGray && waxWeight > 0.001) {
        float fres = pow(max(1.0 - ndv, 0.0), 2.8);
        float wrapSun = sat(dot(N, Lkey) * 0.45 + 0.55);
        vec3 waxCol = mix(vec3(0.32, 0.50, 0.47), vec3(0.54, 0.66, 0.63), wrapSun);
        col += waxCol * fres * waxWeight * (.025 + .085 * ao) * (0.35 + 0.65 * sh);
    }

    // Beer-Lambert succulent subsurface scattering
    if (!isGray && sssWeight > 0.001) {
        float backScatter = pow(max(dot(V, -Lkey), 0.0), 3.0);
        float wrapLight   = sat(dot(-N, Lkey) * 0.5 + 0.5);
        float pathLen     = mix(1.45, 0.28, info.edgeMask) * mix(0.65, 1.15, info.rankU);
        vec3  sigma       = vec3(2.4, 0.65, 2.8);
        vec3  trans       = exp(-sigma * pathLen);
        float sssIntensity = (0.053 * wrapLight + 1.55 * backScatter) * sssWeight;
        if (uLightMode == 3) sssIntensity *= 1.55;
        col += sssTint * trans * sunCol * sssIntensity * (.07+.93*ao)*(.18+.82*sh);
    }

    vec3 R = reflect(-V, N);
    vec3 envRefl = alpineSkyEnv(R, uLightMode);
    vec3 Fenv = fresnelSchlick(ndv, F0);
    col += envRefl * Fenv * (1.0 - rough * 0.72) * ao * 0.40;

    if (!info.isGround && !isGray) {
        float underBounce = sat(-N.y * 0.6 + 0.4) * (1.-smoothstep(.04,.45,p.y));
        col += albedo * groundBounceCol * underBounce * 0.45 * ao;
    }

    return col;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Main Entrypoint
// -----------------------------------------------------------------------------
vec3 samplePlant(vec2 pos) {
    vec2 uv = (pos - 0.5 * uResolution.xy) / uResolution.y;

    float openAmt = sat(uOpen);

    float breath = 0.;
    float baseSwirl = 0.;


    // Hero framing (near overhead): captures full 5-arm rosette with basalt scree margin
    vec3 target = vec3(0.0, 0.235, 0.0);
    float camDist = 4.55+.16*openAmt;
    float camElev = 1.28;
    float baseAz  = 0.36;
    float focal   = 2.02;

    if (uCamMode == 1) {
        // ~2.5x Macro centered squarely into the swirling 5-arm vortex heart
        target  = vec3(0.0, 0.395, 0.0);
        camDist = 1.88;
        camElev = 1.13;
        baseAz  = 0.38;
        focal   = 2.15;
    }

    float ch = cos(camElev);
    float sh = sin(camElev);
    vec3 ro = target + vec3(
        sin(baseAz) * ch * camDist,
        sh * camDist,
        cos(baseAz) * ch * camDist
    );

    vec3 ww = normalize(target - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uv.x * uu + uv.y * vv + focal * ww);

    vec3 col = alpineSkyEnv(rd, uLightMode);

    HitInfo hit = raymarchScene(ro, rd, openAmt, breath, baseSwirl);
    if (hit.hit) {
        vec3 p = ro + rd * hit.t;
        vec3 N = calcNormal(p, openAmt, breath, baseSwirl);
        col = shadeScene(p, N, -rd, hit, openAmt, breath, baseSwirl);

        float fog = .002;
        col = mix(col, alpineSkyEnv(rd, uLightMode), sat(fog));
    }

    float vig = 1.0 - 0.68 * dot(uv, uv);
    col *= vig;

    col = acesToneMap(col * 1.04);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float luma = dot(col, vec3(0.299, 0.587, 0.114));
        col = vec3(luma);
    }

    return col;
}
void main(){
    vec2 d=vec2(.24,-.19);
    fragColor=vec4(.5*(samplePlant(gl_FragCoord.xy+d)+samplePlant(gl_FragCoord.xy-d)),1.);
}
