#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fur-lib-06-musk-ox-skirt
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Original filmic curve credited to Krzysztof Narkowicz (CC0 or MIT).
// This side study uses an exponential shoulder in display space.
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int; uniform int uCamMode; uniform float uLoop;

// =============================================================================
// 06 · muskOxSkirt — Muskox (Ovibos moschatus) flank skirt & inner qiviut wool
// =============================================================================
// Anatomical grounding:
//   - Species / region: Muskox (Ovibos moschatus), mid-flank & ventral skirt.
//   - Primary sources:
//     * Flood, Tedesco & Rowland (1989), "The hair follicle density and seasonal
//       shedding cycle of the muskox (Ovibos moschatus)", Can. J. Zool. 67(5),
//       https://doi.org/10.1139/z89-164
//       (extreme bimodal pelage: very fine, dense, crimped inner qiviut wool
//       ~14-18 um beneath coarse, 30-60+ cm vertically hanging guard hairs).
//     * Rowell et al. (2024), "Variation in Muskox (Ovibos moschatus) Guard Hair
//       Growth Rates", J. Wildl. Dis. https://doi.org/10.7589/jwd-d-23-00101
//       (long continuous guard-hair growth forming the characteristic shaggy
//       vertical skirt curtain).
//   - Rendering references:
//     * Marschner et al. (2003), ACM TOG https://doi.org/10.1145/882262.882345
//     * Chiang et al. (2016), CGF https://doi.org/10.1111/cgf.12830
//     * Kajiya & Kay (1989), SIGGRAPH https://doi.org/10.1145/74333.74361
//
//
// Explicit entry points:
//   FurSpec furSpecDefault()
//   float   furBaseSDF(vec3 p, FurSpec s)
//   float   furOuterBound(vec3 p, FurSpec s)
//   vec3    furFlowDir(vec3 p, vec3 n, FurSpec s)
//   vec4    furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
//                     out vec3 tangent, out vec3 albedo, out float rough, out int compId)
//   vec3    furShadeFibre(vec3 T, vec3 N, vec3 L, vec3 V, vec3 albedo,
//                         float rough, float shadow, float scatter, int compId)
//   vec3    furRender(vec3 ro, vec3 rd, FurSpec s)
//
// Supported uniform controls:
//   uResolution, uTime, uCamPos, uCamTarget, uCamFov
//   uLightMode (0=Hero, 1=Neutral, 2=Grazing, 3=Backlight)
//   uColorMode (0=Natural dark umber + saddle + qiviut, 1=Neutral grayscale, 2=Component ID)
//   uDensity   [0.35, 2.0] default 1.0
//   uLength    [0.35, 2.0] default 1.0 (scales skirt hang length)
//   uModeParam [0.0, 1.0]  0=full winter skirt, 1=parted/shedding qiviut exposure
//   uSeed, uDebugMode (0=Beauty, 1=Tangent, 2=Qiviut/Guard ID, 3=Steps), uBgColor
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightMode;
uniform int   uColorMode;
uniform float uDensity;
uniform float uLength;
uniform float uModeParam;
uniform float uSeed;
uniform int   uDebugMode;
uniform vec3  uBgColor;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

struct FurSpec {
    float qiviutHeight;   // dense inner wool thickness
    float skirtDrop;      // downward hang below ventral belly
    float curtainThick;   // radial thickness of hanging guard-hair curtain
    float density;
    float lengthMul;
    float betaGuard;
    float betaQiviut;
    float seed;
    int   colorMode;
    int   lightMode;
    float modeParam;
};

FurSpec furSpecDefault() {
    FurSpec s;
    float lenMul = clamp(uLength > 0.0 ? uLength : 1.0, 0.35, 2.0);
    float denMul = clamp(uDensity > 0.0 ? uDensity : 1.0, 0.35, 2.0);
    s.qiviutHeight = 0.085 * mix(0.65, 1.25, clamp(lenMul * 0.5, 0.0, 1.0));
    s.skirtDrop    = 0.58 * lenMul;
    s.curtainThick = 0.175;
    s.density      = denMul;
    s.lengthMul    = lenMul;
    s.betaGuard    = 0.21;
    s.betaQiviut   = 0.44;
    s.seed         = uSeed;
    s.colorMode    = uColorMode;
    s.lightMode    = uLightMode;
    s.modeParam    = clamp(uModeParam, 0.0, 1.0);
    return s;
}

// ------------------------------------------------------------------ hashing & noise
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
float hash12(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}
vec2 hash22(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float fbm2(vec2 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = mat2(1.6, 1.2, -1.2, 1.6) * p;
        a *= 0.5;
    }
    return s;
}

// ------------------------------------------------------------------ anatomical flank & curtain frame
// Arched dorsal/flank torso form centered at y = +0.22 so the long skirt has room to hang down.
float furBaseSDF(vec3 p, FurSpec s) {
    vec3 q = p - vec3(0.0, 0.22, 0.0);
    // Horizontal barrel flank (wider in X, moderately deep in Z, arched in Y)
    vec3 r = vec3(0.74, 0.44, 0.50);
    vec3 qn = q / r;
    float k0 = length(qn);
    float k1 = length(qn / r);
    return k0 * (k0 - 1.0) / max(k1, 1e-4);
}

// Draped curtain mid-surface: hugs the upper body above y = 0.22, then hangs
// straight down as a vertical elliptic cylinder below y = 0.22 (gravity drape!).
float curtainSurfaceSDF(vec3 p, FurSpec s) {
    vec3 q = p - vec3(0.0, 0.22, 0.0);
    // Clamp y <= 0 to 0 so the flank cross-section extrudes vertically downward
    vec3 qc = vec3(q.x, max(q.y, 0.0), q.z);
    // Slight inward/outward gentle sway as the skirt hangs down
    float hang = max(-q.y, 0.0);
    float swayX = 0.032 * hang * sin(q.z * 2.6 + s.seed * 1.9);
    float swayZ = 0.025 * hang * cos(q.x * 2.2 + s.seed * 1.3);
    qc.x -= swayX;
    qc.z -= swayZ;
    // Slight natural flare of the skirt near the bottom hem
    float flare = 1.0 + 0.07 * smoothstep(0.0, 0.75, hang);
    vec3 r = vec3(0.74 * flare, 0.44, 0.50 * flare);
    vec3 qn = qc / r;
    float k0 = length(qn);
    float k1 = length(qn / r);
    return k0 * (k0 - 1.0) / max(k1, 1e-4);
}

float furOuterBound(vec3 p, FurSpec s) {
    float dBase = furBaseSDF(p, s) - (s.qiviutHeight + s.curtainThick + 0.04);
    float dCurt = curtainSurfaceSDF(p, s) - (s.curtainThick + 0.06);
    float bottomY = -0.22 - s.skirtDrop - 0.14;
    float dVert = max(bottomY - p.y, p.y - (0.22 + 0.44 + s.curtainThick + 0.06));
    float dSkirtBox = max(dCurt, dVert);
    return min(dBase, dSkirtBox);
}

vec3 baseNormal(vec3 p, FurSpec s) {
    vec2 e = vec2(2.0e-3, -2.0e-3);
    return normalize(
        e.xyy * furBaseSDF(p + e.xyy, s) +
        e.yyx * furBaseSDF(p + e.yyx, s) +
        e.yxy * furBaseSDF(p + e.yxy, s) +
        e.xxx * furBaseSDF(p + e.xxx, s)
    );
}

vec3 curtainNormal(vec3 p, FurSpec s) {
    vec2 e = vec2(2.0e-3, -2.0e-3);
    return normalize(
        e.xyy * curtainSurfaceSDF(p + e.xyy, s) +
        e.yyx * curtainSurfaceSDF(p + e.yyx, s) +
        e.yxy * curtainSurfaceSDF(p + e.yxy, s) +
        e.xxx * curtainSurfaceSDF(p + e.xxx, s)
    );
}

// Seamless cylindrical arc-length coordinate around the flank perimeter (zero atan seam!)
// Uses periodic sin/cos embedding + wrapped cell index so there is never a seam at pi/-pi.
vec2 wrapCurtainCell(float theta, float freq, out float cellIdx, out float localU) {
    // Integer count of cells around full 2*PI perimeter -> exact wrap!
    float N = floor(freq + 0.5);
    float u = (theta / TAU + 0.5) * N; // [0, N)
    float i0 = floor(u);
    cellIdx = mod(i0, N);
    localU = u - i0;
    return vec2(u, N);
}

// Regional flow: broadly downward (-Y) along the flank, parting gently at the dorsal ridge
vec3 furFlowDir(vec3 p, vec3 n, FurSpec s) {
    vec3 down = vec3(0.0, -1.0, 0.0);
    vec3 t = down - n * dot(down, n);
    float tl = length(t);
    if (tl < 1e-3) {
        // Near dorsal crown: gently part outward to left/right flanks
        vec3 side = normalize(vec3(p.x * 0.25, -0.15, p.z + (p.z >= 0.0 ? 0.08 : -0.08)));
        t = normalize(side - n * dot(side, n));
    } else {
        t /= tl;
    }
    return t;
}

// Evaluate one layer of vertical hanging guard-hair curtain at cylindrical angle theta,
// radial offset rOff from curtainSurfaceSDF, and world height y.
// Returns (density, strandTone, tipFactor, lateralSlope)
vec4 evalCurtainLayer(float theta, float rOff, float y, float layerIdx, float Nstrips,
                      float rCenter, float rThick, float yBottomBase, FurSpec s,
                      out float strandIdOut, out float swayDeriv) {
    float N = floor(Nstrips + 0.5);
    float uRaw = (theta / TAU + 0.5) * N;
    // Gentle vertical wave along the hanging curtain (broad drape, NOT tight curls)
    float yRel = clamp((0.55 - y) / max(0.75 + s.skirtDrop, 0.2), 0.0, 1.4);
    float wavePhase = y * 3.1 + layerIdx * 2.7 + s.seed * 3.1;
    float sway = 0.36 * yRel * sin(wavePhase + sin(theta * 3.0 + layerIdx));
    swayDeriv = 0.36 * yRel * 3.1 * cos(wavePhase + sin(theta * 3.0 + layerIdx)) / max(N, 1.0);

    float u = uRaw + sway;
    float baseCell = floor(u);

    float bestOcc = 0.0;
    float bestTone = 0.5;
    float bestTip = 0.0;
    float bestId = 0.0;

    // Check 3 neighboring vertical strand ribbons around the wrapped perimeter
    for (int k = -1; k <= 1; k++) {
        float cid = mod(baseCell + float(k) + N * 4.0, N);
        vec2 rnd = hash22(vec2(cid + layerIdx * 37.0, 11.3 + s.seed * 7.1));
        vec2 rnd2 = hash22(vec2(cid * 1.7 + layerIdx * 19.0, 29.1 + s.seed * 3.7));

        // Broad curtain sheet parting (macro gaps between hanging panels, stronger when shedding)
        float panelWave = sin(theta * 7.0 + layerIdx * 1.9 + s.seed * 2.3)
                        + 0.55 * sin(theta * 13.0 - layerIdx * 1.1 + s.seed * 4.1);
        float partMask = smoothstep(-0.85 + s.modeParam * 0.95, 0.15 + s.modeParam * 0.75, panelWave);

        // Each strand has its own root height (higher on dorsal saddle, lower on flanks)
        float yTop = 0.52 + 0.14 * rnd2.x;
        // Individual shaggy hem drop (long hanging curtain with irregular vertical fringes)
        float dropVar = mix(0.62, 1.18, rnd.x) * (0.85 + 0.25 * sin(theta * 5.0 + 1.1 + s.seed));
        float yBot = yBottomBase - s.skirtDrop * dropVar * (0.78 + 0.22 * partMask);

        if (y > yTop || y < yBot) continue;

        float along = clamp((yTop - y) / max(yTop - yBot, 0.08), 0.0, 1.0);
        // Radial position of this strand: emerges from body at top, drapes into curtain thickness
        float rTarget = rCenter + (rnd2.y - 0.5) * rThick * (0.35 + 0.65 * smoothstep(0.0, 0.35, along));
        // Slight outward splay near bottom hem for wispy outer strands
        rTarget += (layerIdx > 1.5 ? 0.022 * along * along : 0.006 * along);

        // Horizontal ribbon center within cell + fine internal micro-strand waviness
        float centerU = (baseCell + float(k)) + 0.5 + 0.38 * (rnd.y - 0.5)
                      + 0.12 * sin(y * 9.5 + rnd.x * TAU);
        float du = abs(u - centerU);

        // Broad overlapping curtain locks for L0/L1; thinner stray guard strands for L2
        float halfW = mix(0.72, 0.14, pow(along, 1.35)) * mix(0.78, 1.24, rnd2.x);
        if (layerIdx > 1.5) halfW *= 0.44; // sparse outer wispy guard hairs

        float dr = abs(rOff - rTarget);
        float halfR = rThick * mix(0.48, 0.18, pow(along, 1.15));
        if (layerIdx > 1.5) halfR = max(halfR * 0.62, 0.017); // >= 2 ray steps thick -> zero stipple

        // Elliptical cross-section of a coarse guard-hair lock/strand
        float dNorm = length(vec2(du / max(halfW, 0.04), dr / max(halfR, 0.012)));
        // Fine individual fibre striations inside each broad hanging lock
        float stria = 0.50 + 0.50 * sin((u - centerU) * 16.0 + rnd.x * 12.0 + y * 1.8);
        float occ = smoothstep(1.12, 0.36, dNorm) * mix(0.68, 1.0, stria);

        // Soft fade at very top root merge & ragged bottom tips
        occ *= smoothstep(0.0, 0.07, along) * smoothstep(1.0, 0.80, along);
        // Sparse outer strands: keep ~40% of outer strands so individual fibres stand out against dark bg
        if (layerIdx > 1.5) {
            occ *= step(0.60, rnd2.x);
        } else {
            occ *= mix(0.48, 1.0, partMask);
        }

        if (occ > bestOcc) {
            bestOcc = occ;
            bestTone = rnd.y;
            bestTip = along;
            bestId = cid;
        }
    }

    strandIdOut = bestId;
    return vec4(bestOcc, bestTone, bestTip, swayDeriv);
}

// ------------------------------------------------------------------ procedural fur sample
vec4 furSample(vec3 p, vec3 n, float h, float hNorm, FurSpec s,
               out vec3 tangent, out vec3 albedo, out float rough, out int compId) {
    float theta = atan(p.x, p.z);
    float dCurt = curtainSurfaceSDF(p, s);

    // 1. Dense inner qiviut underwool hugging the body SDF (h = furBaseSDF)
    float qOcc = 0.0;
    float qTone = 0.5;
    float qNorm = clamp(h / max(s.qiviutHeight, 1e-4), 0.0, 1.0);
    if (h >= 0.0 && h < s.qiviutHeight * 1.05) {
        // Fine crimped wool texture using seamless 3D coordinates (no polar seam)
        vec3 qp = p * 26.0 + vec3(s.seed * 3.1, 0.0, s.seed * 1.7);
        float crimp = sin(qp.y * 2.4 + vnoise2(qp.xz * 0.9) * 4.5);
        float tufts = fbm2(vec2(theta * 6.0, p.y * 14.0) + s.seed);
        float dens = smoothstep(1.0, 0.12, qNorm) * (0.72 + 0.28 * tufts) * (0.82 + 0.18 * crimp);
        // Solid basal wool near skin
        dens = max(dens, smoothstep(0.45, 0.04, qNorm) * 0.92);
        qOcc = clamp(dens * s.density, 0.0, 1.0);
        qTone = tufts;
    }

    // 2. Three overlapping vertical guard-hair curtain layers
    float id0, sw0, id1, sw1, id2, sw2;
    float freqScale = sqrt(clamp(s.density, 0.35, 2.0));

    // Inner heavy curtain: hugs qiviut, hangs to mid-skirt
    // Inner heavy curtain: hugs qiviut, hangs to mid-skirt, softens lower body edge
    vec4 L0 = evalCurtainLayer(theta, dCurt, p.y, 0.0, 34.0 * freqScale,
                               0.052, 0.072, -0.14, s, id0, sw0);
    // Mid broad hanging curtain: main shaggy skirt volume
    vec4 L1 = evalCurtainLayer(theta, dCurt, p.y, 1.0, 44.0 * freqScale,
                               0.102, 0.080, -0.24, s, id1, sw1);
    // Sparse outer wispy guard strands: long individual fibres visible against dark backdrop
    vec4 L2 = evalCurtainLayer(theta, dCurt, p.y, 2.0, 62.0 * freqScale,
                               0.152, 0.062, -0.32, s, id2, sw2);
    float gOcc = max(L0.x, max(L1.x, L2.x));
    float gTone = L2.x >= max(L0.x, L1.x) ? L2.y : (L1.x >= L0.x ? L1.y : L0.y);
    float gTip  = L2.x >= max(L0.x, L1.x) ? L2.z : (L1.x >= L0.x ? L1.z : L0.z);
    float gSway = L2.x >= max(L0.x, L1.x) ? sw2  : (L1.x >= L0.x ? sw1  : sw0);

    // Choose dominant component (guard hair sits outside qiviut)
    bool isGuard = (gOcc > qOcc * 0.55) && (gOcc > 0.02);
    float totalOcc = clamp(max(qOcc, gOcc * clamp(s.density, 0.35, 2.0)), 0.0, 1.0);

    vec3 flow = furFlowDir(p, n, s);
    vec3 azDir = normalize(vec3(cos(theta), 0.0, -sin(theta)));

    if (isGuard) {
        compId = (L2.x >= max(L0.x, L1.x)) ? 2 : 1; // 2=sparse outer guard, 1=main skirt guard
        // Vertical hanging tangent with gentle drape sway
        vec3 hangDir = normalize(vec3(0.0, -1.0, 0.0) + azDir * (gSway * 0.55));
        float onBody = smoothstep(-0.08, 0.25, p.y);
        tangent = normalize(mix(hangDir, flow, onBody * 0.65) + n * (0.08 * (1.0 - gTip)));
        rough = s.betaGuard;
    } else {
        compId = 0; // inner qiviut wool
        tangent = normalize(flow + n * 0.45 + azDir * (0.25 * (qTone - 0.5)));
        rough = s.betaQiviut;
    }

    // Colour & material variation
    if (s.colorMode == 1) {
        // Neutral comparable grayscale
        float v = isGuard ? mix(0.32, 0.52, gTone) * mix(0.82, 1.08, gTip)
                          : mix(0.46, 0.60, qTone) * mix(0.75, 1.0, qNorm);
        albedo = vec3(v);
    } else if (s.colorMode == 2) {
        // Component ID diagnostic (qiviut=warm cream, main skirt=blue, outer sparse strands=amber)
        albedo = (compId == 0) ? vec3(0.75, 0.68, 0.55)
               : (compId == 1) ? vec3(0.24, 0.50, 0.78)
                               : vec3(0.92, 0.58, 0.16);
    } else {
        if (isGuard) {
            // Muskox dark chocolate-umber skirt + warm taupe dorsal saddle + subtle weathered tips
            float saddle = smoothstep(0.24, 0.56, p.y) * smoothstep(0.50, 0.05, abs(p.x));
            vec3 darkSkirt = mix(vec3(0.045, 0.032, 0.025), vec3(0.105, 0.076, 0.056), gTone);
            vec3 saddleCol = mix(vec3(0.22, 0.17, 0.125), vec3(0.32, 0.25, 0.185), gTone);
            vec3 tipBleach = vec3(0.16, 0.118, 0.086);
            vec3 col = mix(darkSkirt, saddleCol, saddle * 0.70);
            // Weathered lighter tips (subtle, never harsh white strings)
            col = mix(col, tipBleach, smoothstep(0.62, 1.0, gTip) * (compId == 2 ? 0.50 : 0.32));
            albedo = col;
        } else {
            // Qiviut inner wool: soft muted ash-brown / warm gray-taupe
            albedo = mix(vec3(0.24, 0.20, 0.17), vec3(0.38, 0.33, 0.28), qTone) * mix(0.68, 1.0, qNorm);
        }
    }

    return vec4(albedo, totalOcc);
}

// ------------------------------------------------------------------ Marschner/Chiang fibre shading
float gaussLobe(float x, float b) {
    return exp(-0.5 * x * x / (b * b)) / (b * 2.5066283);
}

vec3 fibrePigment(vec3 c, float beta) {
    float b2 = beta * beta;
    float k = 5.969 - 0.215 * beta + 2.532 * b2 - 10.73 * b2 * beta + 5.574 * b2 * b2;
    vec3 l = log(clamp(c, 1e-4, 0.999)) / k;
    return l * l;
}

vec3 furShadeFibre(vec3 T, vec3 N, vec3 L, vec3 V, vec3 albedo,
                   float rough, float shadow, float scatter, int compId) {
    float sI = clamp(dot(L, T), -1.0, 1.0);
    float sR = clamp(dot(V, T), -1.0, 1.0);
    float tI = asin(sI), tR = asin(sR);
    float th = 0.5 * (tI + tR), td = 0.5 * (tI - tR);

    vec3 Lp = L - T * sI, Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-8)), -1.0, 1.0);
    float chalf = sqrt(0.5 + 0.5 * cphi);
    float shalf = sqrt(0.5 - 0.5 * cphi);
    float cd = max(cos(td), 0.28);
    float cI = sqrt(max(1.0 - sI * sI, 0.0));
    float norm = cI / (cd * cd);

    float F = 0.045 + 0.955 * pow(clamp(1.0 - cd * chalf, 0.0, 1.0), 5.0);
    vec3 sigma = fibrePigment(albedo, rough);
    float ct = sqrt(max(1.0 - (1.0 - cd * cd) / 2.4, 0.22));
    vec3 A1 = exp(-sigma * (0.85 + 0.35 * chalf * chalf) / ct);

    float tilt = (compId == 0) ? 0.025 : 0.052;
    vec3 R = vec3(F * 0.24 * chalf * gaussLobe(th + 2.0 * tilt, rough)) * norm;
    float nTT = exp(-7.0 * chalf * chalf) * 0.45 + pow(shalf, 14.0) * 0.85;
    vec3 TT = (1.0 - F) * (1.0 - F) * A1 * sqrt(A1) * 0.48 * nTT * gaussLobe(th - tilt, 0.6 * rough + 0.05) * norm;
    vec3 TRT = (1.0 - F) * (1.0 - F) * 0.14 * A1 * A1 * (0.4 + 0.6 * chalf) * gaussLobe(th - 3.0 * tilt, 2.0 * rough) * norm;

    float nl = clamp((dot(N, L) + 0.42) / 1.42, 0.0, 1.0);
    vec3 diff = albedo * (0.48 * nl + 0.52 * cI * nl) * 0.92;

    float specScale = (compId == 0) ? 0.18 : (compId == 2 ? 0.44 : 0.36);
    vec3 spec = clamp(R + TRT, 0.0, 1.2) * specScale;
    // Outer sparse guard hairs catch rim transmission cleanly against dark backdrops
    vec3 trans = clamp(TT, 0.0, 1.2) * scatter * (compId == 2 ? 1.15 : 0.70);

    return diff * shadow + spec * shadow + trans;
}

// ------------------------------------------------------------------ lighting & studio
void getLights(int mode, out vec3 L1, out vec3 C1, out vec3 L2, out vec3 C2, out vec3 amb) {
    if (mode == 1) {
        L1 = normalize(vec3(0.58, 0.72, 0.62));
        C1 = vec3(1.55);
        L2 = normalize(vec3(-0.70, 0.35, -0.45));
        C2 = vec3(0.55);
        amb = vec3(0.22);
    } else if (mode == 2) {
        L1 = normalize(vec3(0.92, 0.18, -0.32));
        C1 = vec3(2.10, 2.02, 1.90);
        L2 = normalize(vec3(-0.65, 0.45, 0.55));
        C2 = vec3(0.26, 0.28, 0.32);
        amb = vec3(0.11);
    } else if (mode == 3) {
        L1 = normalize(vec3(-0.20, 0.42, -0.90));
        C1 = vec3(2.45, 2.35, 2.15);
        L2 = normalize(vec3(0.55, 0.35, 0.75));
        C2 = vec3(0.32, 0.34, 0.38);
        amb = vec3(0.12);
    } else {
        // Cool Arctic daylight key + crisp rim to separate dark umber guard strands
        L1 = normalize(vec3(0.60, 0.72, 0.58));
        C1 = vec3(1.75, 1.72, 1.68);
        L2 = normalize(vec3(-0.74, 0.32, -0.58));
        C2 = vec3(0.82, 0.88, 0.98);
        amb = vec3(0.22, 0.23, 0.25);
    }
}

// Projected flank in camera-facing layers. Units are 1/900 frame height.
// The object-space follicle API above remains available for volume hosts.
#define S smoothstep
float N(vec2 p){return vnoise2(p)-.5;}
float F(vec2 p){return fbm2(p)-.469;}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float ground(vec2 p){
 return F(p/vec2(65,25))+.62*F(p/vec2(16,9))+.28*F(p/3.);
}
vec3 rubble(vec3 c,vec2 p,float size,float density){
 vec2 uv=p/vec2(size,size*.52);
 uv+=vec2(.27*uv.y,-.17*uv.x);
 for(int j=-1;j<=1;j++)
 for(int i=-1;i<=1;i++){
 vec2 id=floor(uv)+vec2(i,j);
 vec2 v=uv-id-.5;
 vec2 h=hash22(id);
 v-=(h-.5)*.97;
 if(dot(v,v)>.53)continue;
 float rad=.09+.28*hash12(id-71.);
 v.x+=.35*(h.y-.5)*v.y;
 float d=max(length(v)*.86,max(abs(v.x),abs(v.y)))-rad+.19*F(p/7.);
 float grain=F(p/3.);
 float lit=S(-.08,.06,-v.y-.34*v.x+.34*F(p/8.));
 vec3 stone=mix(vec3(.18,.15,.12),vec3(.57,.56,.52),h.y)*(.46+.68*lit+.37*grain);
 float f=S(.0,.12,density-hash12(id+17.));
 c*=1.-f*.66*bell(length((v-vec2(.03,.12))/vec2(.31,.23)));
 c=mix(c,stone,f*(1.-S(-1.,1.,d*size)));
 }return c;
}
vec3 land(vec2 p){
 float h=ground(p), slope=ground(p+vec2(.6,1.))-h;
 float sharp=S(675.,800.,p.y);
 vec3 c=mix(vec3(.43,.42,.37),vec3(.36,.28,.19),S(-.2,.2,F(p/60.)));
 c*=.96+.7*h+sharp*(2.3*slope+.15*N(p));
 c=mix(vec3(.71,.75,.76)+.18*F(p/vec2(200,23)),c,S(465.,745.,p.y));
 float coverage=S(660.,782.,p.y)*(.48+F(p/97.));
 c=rubble(c,p,97.,.87*coverage);
 c=rubble(c,p,39.,.83*coverage);
 c=rubble(c,p,13.,.76*coverage);
 return c*(1.-.54*bell((p.y-770.)/76.));
}
vec3 leg(vec3 bg, vec2 p,float k,float farSide){
 float y=p.y, x=p.x+k*max(115.-abs(y-675.),0.)*.24;
 p.x+=k*93.+farSide*128.;
 float h=F(p/9.),a=abs(x);
 float fuzz=F((p+vec2(k*y*.13,0.))/vec2(2.,14.));
 float width=38.+8.*bell((y-686.)/26.)+max(700.-y,0.)*.22+6.*bell((y-755.)/12.);
 float toe=S(746.,756.,y+17.*h+18.*fuzz-.14*x-.15*a);
 float u=x+max(y-751.,0.)*(.39-.09*k);
 float d=mix(a-width-9.*h-9.*fuzz,abs(u)-42.-.24*(y-755.)+2.8*h+.082*sq(max(y-783.,0.)),toe);
 d=max(d,y-793.+.0024*sq(u)+12.*h+4.*F(p/3.));
 bg*=1.-.8*bell((x+10.)/73.)*bell((y-791.)/10.);
 float l=(.66+.35*bell((x+14.)/19.)-.31*sq(x/44.)+.43*h+.48*fuzz)*(.17+.83*S(589.,774.,y));
 vec3 c=mix(mix(vec3(.31,.24,.2),vec3(.59,.53,.45),S(637.,702.,y+33.*h)),vec3(.24,.22,.20)*(.84+.55*h+.19*bell((y-763.+.16*u)/4.)+.22*F(p/vec2(11.,2.))),toe)*l;
 c*=1.-.66*toe*bell((u+25.+.34*(y-775.))/3.);
 return mix(bg,(.045+max(c,vec3(0.))*(1.-.6*S(779.,794.,y+12.*h)))*(1.-.43*farSide),1.-S(-1.,1.,d));
}
float gust(float t){return sin(t)+.38*sin(2.*t-.9)+.13*sin(3.*t+.1);}
vec3 flank(vec2 p,FurSpec s){
 float x=p.x,y=p.y;
 float shoulder=bell((x-176.)/257.), hip=bell((x-1170.)/239.);
 float top=91.-156.*shoulder-43.*hip+19.*F(vec2(x*.012,2.));
 vec3 c=vec3(.73,.78,.81)+.21*F(p/220.)+.052*F(p/vec2(66,19));
 if(y>420.){
 c=land(p);
 c=leg(c,p-vec2(399,-32),-.76,1.);
 c=leg(c,p-vec2(1126,-36),.21,1.);
 c=leg(c,p-vec2(963,0),1.35,0.);
 c=leg(c,p-vec2(218,13),-.2,0.);
 }
 if(max(max(uBgColor.x,uBgColor.y),uBgColor.z)>0.)c=uBgColor;
 if(y<top-32.||y>760.)return c;
 float t=TAU*fract(uTime/3.)-.0018*x;
 float drop=S(250.,780.,y);
 float wind=drop*drop*43.*gust(t-1.55*drop);
 vec2 q=p-vec2(wind,0.)+vec2(s.seed,0.);
 float saddle=S(350.,620.,x)*(1.-S(920.,1220.,x));
 float coatLight=.54+.63*bell((y-top-88.)/201.)+.27*shoulder-.21*bell((x-435.)/107.);
 float pale=.79*saddle*(1.-S(40.,247.,y-top+110.*F(q/93.)));
 float bottom=570.+81.*shoulder+36.*hip+81.*bell((x-638.)/259.)+(s.lengthMul<1.?225.:45.)*(s.lengthMul-1.)+72.*F(vec2(q.x/136.,8.));
 float flow=50.*F(q/vec2(165,184))+51.*shoulder*bell((y-331.)/292.)-55.*hip*bell((y-424.)/252.);
 for(int i=0;i<13;i++){
  float z=float(i)/12.;
  float lag=(z-.46)*.95;
  float swing=drop*drop*(39.+14.*z)*gust(t-(1.66-lag)*drop);
  vec2 r=q+vec2((wind-swing)+flow+float(i)*78.43,39.7*float(i));
  r.x+=23.*F(r/vec2(65,86))+8.*F(r/vec2(19,36))+1.2*N(r/8.);
  float locks=F(r/vec2(29.,129.)), tufts=N(r/vec2(6.,45.));
  float hair=N(r/vec2(1.47,23.)), fine=N(r/vec2(.79,11.));
  float abrasion=N(r/vec2(1.23,118.));
  float end=bottom-297.*sq(z-.31)+134.*locks+62.*tufts+26.*hair+54.*abrasion;
  end-=.55*max(end-700.,0.);
  end=min(739.,end);
  float a=S(-6.,7.,y-top+19.*tufts+9.*fine+13.*locks)*S(-9.,16.,end-y);
  a*=S(-.38,.24,locks+.43*tufts+.51*hair+.19*fine+.18-.55*z);
  a=1.-pow(max(0.,1.-a),s.density);
  float wool=S(.19,.4,F(r/vec2(62,58))+.22*s.modeParam+.12*F(q/6.))*(1.-S(365.,576.,y));
  float pocket=F(vec2((q.x+flow)*.017,q.y*.006));
  float occlusion=.89+.33*S(-.16,.18,locks+.52*tufts)-.23*S(.02,.19,F(r/vec2(43,64)));
  float value=occlusion*(.93+1.22*pocket)*(.21+.29*locks+.088*tufts+.156*hair+.11*fine)*(.55+.72*z);
  vec3 coat=mix(vec3(1.,.81,.68),vec3(1.39,1.32,1.20),pale)*value;
  coat=mix(coat,vec3(.53,.48,.42)*(.89+.71*F(r/4.)),wool);
  float wear=1.-S(.01,125.,end-y);
  coat*=coatLight*(1.+.27*wear);
  coat*=1.+.42*abrasion+.13*N(r/vec2(.55,7.));
  coat+=vec3(.071,.076,.083)*S(.04,.38,hair+.34*fine)*bell((y-top-141.+220.*locks)/145.);
  if(s.lightMode==2)coat*=.78+.9*shoulder+hair;
  if(s.lightMode==3)coat*=.59+1.65*bell((y-top)/64.)+1.3*bell((end-y)/29.);
  if(s.colorMode==2||uDebugMode==2)coat=mix(vec3(.17,.48,.79),vec3(.9,.69,.37),wool);
  if(uDebugMode==1)coat=.5+.5*normalize(vec3(dFdy(r.x),-max(.1,abs(dFdx(r.x))),.15));
  if(uDebugMode==3)coat=vec3(z,a,.2);
  c=mix(c,max(coat,vec3(.035)),a);
 }
 // Ragged islands of shed undercoat. Ends respond before the heavy skirt.
 vec2 b=q-vec2(7.*gust(t+.33)*S(233.,500.,y),0.);
 float w=F((b+vec2(flow,0))/vec2(72.,123.))+.42*F(b/24.)+.16*F(b/6.);
 float shed=S(.055,.32,w+.145*s.modeParam)*S(12.,105.,y-top)*(1.-S(370.,553.,y));
 if(uDebugMode==0&&s.colorMode!=2)c=mix(c,vec3(.38,.35,.32)*(.95+F(b/11.)),shed*.64);
 for(int i=0;i<5;i++){
   vec2 r=b+float(i)*157.26;
   r.x+=23.*F(r/32.)+2.6*F(r/5.)+.78*sin(r.y*.87+8.*N(r/8.));
   float crimp=N(r/vec2(.96,8.));
   float a=S(.04,.42,crimp+.42*F(r/8.))*shed;
   vec3 fleece=vec3(.58,.54,.49)*(.89+.68*F(r/4.)+.27*crimp);
   if(s.colorMode==2||uDebugMode==2)fleece=vec3(.9,.69,.37);
   if(uDebugMode!=1&&uDebugMode!=3)c=mix(c,fleece,a*.65);
 }
 // Surface guard hairs crossing from adjacent locks
 for(int i=0;i<12;i++){
  float id=float(i);
  vec2 r=q+vec2(drop*drop*9.*gust(t+id*.23)+id*143.7+flow*.79,id*121.);
  r.x+=68.*F(r/vec2(91,84))+11.*F(r/vec2(25,41))+1.3*N(r/9.);
  vec2 v=r/vec2(1.41,39.);
  float hair=N(v);
  float px=min(1.,(uCamMode==1?308.:774.)/uResolution.y);
  float a=(.4*S(.21,.5,hair)+.3*S(.21,.5,N(v+vec2(.48*px,0)))+.3*S(.21,.5,N(v-vec2(.48*px,0))))*S(-.18,.16,N(r/vec2(13,79)));
  a*=S(-12.,13.,y-top)*S(-5.,42.,bottom+135.*F(r/vec2(46,152))-y);
  vec3 fibre=vec3(.49,.44,.39)*(.7+N(r/vec2(4,74))+.4*N(r/3.))*coatLight;
  // Sparse caught ends, with projected width filtered over a pixel
  float thread=r.x+2.*N(r/vec2(24.,17.));
  float random=hash11(floor(thread/7.)+id*19.);
  float line=1.-S(.035,.23+.60*px,abs(mod(thread,7.)-2.-3.*random));
  float lengthMask=S(-.13,.29,N(vec2(floor(thread/7.),r.y*.011)));
  float glint=line*lengthMask*S(-19.,6.,y-top+13.*N(r/14.))*S(-4.,16.,bottom+184.*F(r/vec2(73.,204.))-y);
  if(uDebugMode==0&&s.colorMode!=2)c=mix(c,fibre*(.96+.23*random*glint),(.66*a+.70*glint/(1.+px))*(1.-S(721.,747.,y)));
 }
 return c;
}
vec3 furRender(vec3 ro,vec3 rd,FurSpec s){
 float z=max(.06,abs(rd.z));
 vec2 p=ro.xy+rd.xy*abs(ro.z)/z;
 return flank(vec2(600,450)+p*vec2(600,-600),s);
}
void main(){
 vec2 st=(gl_FragCoord.xy-.5*uResolution)/max(uResolution.y,1.);
 vec3 ro=length(uCamPos)>.001?uCamPos:vec3(0,0,2.379);
 // This relief is defined in side elevation. Limit yaw and pitch
 // at the camera, keeping the ground plane straight across the crop.
 if(length(uCamPos)>.001){
   vec3 eye=ro-uCamTarget;
   float dist=max(length(eye),.001);
   vec2 tilt=clamp(eye.xy/dist,vec2(-.16,-.09),vec2(.16,.09));
   ro=uCamTarget+clamp(dist,1.1,2.53)*normalize(vec3(tilt,eye.z<0.?-1.:1.));
 }
 vec3 fw=length(uCamTarget-ro)<.001?vec3(0,0,-1):normalize(uCamTarget-ro);
 vec3 rt=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
 float scale=2.*tan(radians(uCamFov>1.?uCamFov:35.)*.5);
 if(uCamMode==1)st=st*.4+vec2(-.093,.063);
 vec3 c=vec3(0.);
 int samples=uCamMode==1?2:4;
 for(int i=0;i<samples;i++){
   vec2 offset=samples==2?vec2(.245,.12)*(2.*float(i)-1.):mat2(.4,.2,-.2,.4)*(vec2(i%2,i/2)-.5);
   vec2 uv=st+offset*(uCamMode==1?.4:1.)/max(1.,uResolution.y);
   c+=furRender(ro,normalize(fw+scale*(uv.x*rt+uv.y*cross(rt,fw))),furSpecDefault());
 }
 c/=float(samples);
 if(uLightMode==1||uColorMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
 c=max(c,vec3(.021));
 if(uDebugMode==0&&uColorMode!=2){
  vec3 high=max(c-.64,vec3(0.));
  c=min(c,vec3(.64))+.35*(1.-exp(-high/.35));
 }
 fragColor=vec4(c,1.);
}
