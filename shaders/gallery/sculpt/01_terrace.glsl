#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
// Shared constants, hashes, noise, Voronoi, and signed distance functions.
// Every lib/NN_*.glsl file depends on this one and on nothing else unless it
// says so in its header.

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ------------------------------------------------------------------ support
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float hash13(vec3 q) { q = fract(q * .1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
vec2  hash22(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
vec3  hash32(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
vec3  hash33(vec3 q) { q = fract(q * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yxx) * q.zyx); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float vnoise(vec3 p) {
    vec3 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec2 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= .5; } return s; }
float fbm(vec3 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.02 + vec3(3.1, 1.7, 5.3); a *= .5; } return s; }

mat2  rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Box and capped cylinder formulas by Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
float sdBox(vec3 p, vec3 b) { vec3 q = abs(p) - b; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.); }
float sdCylinder(vec3 p, float r, float h) { vec2 d = vec2(length(p.xz) - r, abs(p.y) - h); return min(max(d.x, d.y), 0.) + length(max(d, 0.)); }

// 2D Voronoi with exact border distance. Returns (distance to cell border, F1, cell id).
vec3 voronoi2(vec2 x, float jitter) {
    vec2 n = floor(x), f = x - n, mg = vec2(0), mr = vec2(0);
    float md = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0) continue;
        vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        vec2 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec2 c0 = mg + .5 - f;
    for (int j = -2; j <= 2; j++) {
        float dy = max(abs(c0.y + float(j)) - hj, 0.), dy2 = dy * dy;
        if (dy2 >= t2) continue;
        for (int i = -2; i <= 2; i++) {
            if (abs(i) <= 1 && abs(j) <= 1) continue;
            float dx = max(abs(c0.x + float(i)) - hj, 0.);
            if (dx * dx + dy2 >= t2) continue;
            vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
            }
        }
    }
    return vec3(me, rmr, hash12(n + mg));
}

// 3D Voronoi with exact border distance. Returns (distance to cell wall, F1, cell id).
vec3 voronoi3(vec3 x, float jitter) {
    vec3 n = floor(x), f = x - n, mg = vec3(0), mr = vec3(0);
    float md = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec3 g = vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0 && k == 0) continue;
        vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        vec3 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec3 c0 = mg + .5 - f;
    for (int k = -2; k <= 2; k++) {
        float dz = max(abs(c0.z + float(k)) - hj, 0.), dz2 = dz * dz;
        if (dz2 >= t2) continue;
        for (int j = -2; j <= 2; j++) {
            float dy = max(abs(c0.y + float(j)) - hj, 0.), dyz2 = dz2 + dy * dy;
            if (dyz2 >= t2) continue;
            for (int i = -2; i <= 2; i++) {
                if (abs(i) <= 1 && abs(j) <= 1 && abs(k) <= 1) continue;
                float dx = max(abs(c0.x + float(i)) - hj, 0.);
                if (dx * dx + dyz2 >= t2) continue;
                vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
                vec3 dr = r - mr;
                float dr2 = dot(dr, dr);
                if (dr2 > 1e-5) {
                    float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                    if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
                }
            }
        }
    }
    return vec3(me, rmr, hash13(n + mg));
}

// ------------------------------------------------------------------ shaping
float sat(float x) { return clamp(x, 0., 1.); }
float linstep(float a, float b, float x) { return clamp((x - a) / (b - a), 0., 1.); }
float fallstep(float lo, float hi, float x) { return 1. - smoothstep(lo, hi, x); }      // 1 below lo, 0 above hi
float bias(float x, float b) { return x / ((1. / b - 2.) * (1. - x) + 1.); }             // Schlick; b = .5 is identity
float gain(float x, float g) { return x < .5 ? .5 * bias(2. * x, g) : 1. - .5 * bias(2. - 2. * x, g); }

// ------------------------------------------------------------------ noise with analytic gradient
// Quintic value noise. Each sample returns the value followed by its spatial derivatives.
vec3 noisePlaneSample(vec4 corners, vec2 weight, vec2 slope) {
    // Corners run left-to-right in the lower row, then left-to-right in the upper row.
    vec2 rows = mix(corners.xz, corners.yw, weight.x);
    float value = mix(rows.x, rows.y, weight.y);
    vec2 rowDifferences = corners.yw - corners.xz;
    float dx = mix(rowDifferences.x, rowDifferences.y, weight.y) * slope.x;
    return vec3(value, dx, (rows.y - rows.x) * slope.y);
}

vec3 noised(vec2 p) {
    vec2 base = floor(p);
    vec2 t = p - base;
    vec2 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec2 bell = t * (1. - t);
    vec4 samples = vec4(hash12(base), hash12(base + vec2(1, 0)),
                        hash12(base + vec2(0, 1)), hash12(base + vec2(1, 1)));
    return noisePlaneSample(samples, weight, 30. * bell * bell);
}

vec4 noised(vec3 p) {
    vec3 base = floor(p);
    vec3 t = p - base;
    vec3 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec3 bell = t * (1. - t);
    vec3 slope = 30. * bell * bell;
    vec4 bottom = vec4(hash13(base), hash13(base + vec3(1, 0, 0)),
                       hash13(base + vec3(0, 1, 0)), hash13(base + vec3(1, 1, 0)));
    vec4 top = vec4(hash13(base + vec3(0, 0, 1)), hash13(base + vec3(1, 0, 1)),
                    hash13(base + vec3(0, 1, 1)), hash13(base + vec3(1, 1, 1)));
    vec3 lower = noisePlaneSample(bottom, weight.xy, slope.xy);
    vec3 upper = noisePlaneSample(top, weight.xy, slope.xy);
    return vec4(mix(lower, upper, weight.z), (upper.x - lower.x) * slope.z);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-01-terrace
// =============================================================================
// 01 · terrace — Houdini HeightField Terrace, grown into irrigated paddy benches
// =============================================================================
// Process. Hill farmers cut a slope into level benches. Each bench (tread) is
// dug slightly back into the hill so water collects against the next wall, and
// its outer edge carries a compacted earth bund that holds the paddy water. The
// wall (riser) is battered back for stability, its crest rounds off under foot
// traffic and rain, and soil slumping off it piles up as a talus fillet at the
// foot. Levels are never evenly spaced — each bench follows what the ground
// allowed — and rills that cross the terraces breach bunds and notch risers.
//
// Section through one step, uphill to the right (phase f runs 0 → 1):
//
//                                        crest ╭── next tread
//                                             ╱
//             bund                     face  ╱   ← batter: face spans `batter` of f
//   ─╮        ╭─╮  water  ~~~~~~~~~~~~~~~~~ ╱
//    ╰────────╯ ╰─._  tread (back-slope)   ╱
//    ↑ crest of     ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾╯ ← talus fillet at the foot
//    riser below   f=0 ─────────────────────────────── f=1
//
// The terraced height is h = (lo + P(f)·(hi − lo) + bund + rows) / steps, where
// [lo, hi) is the jittered phase band of the level and P is a closed-form
// profile: max(tread line, face line) with the foot corner rounded by smax
// (talus) and the crest rounded by smin. P(0) = 0 and P(1) = 1 exactly, and the
// bund/row terms vanish at both ends, so h is continuous and, apart from the
// bund bump and back-slope (both a few % of a step), monotonic in x.
//
// Spec (TerraceSpec)                                           default
// Amounts (0 = that feature off): jitter, crest, talus, backSlope, bund, water,
// breakup, gully, gullyCut, rows, rowDepth. Scales marked > 0 are required.
//   steps        levels per unit of input height, > 0            8
//   jitter       riser shift per level, fraction of a step       .4      [0, .45]  (≤ .45 keeps levels ordered)
//   batter       face width as fraction of the step phase, > 0   .22     [.05, .6] smaller = steeper wall
//   crest        crest rounding, step-height units               .12     [0, .4]   0 = sharp crest
//   talus        foot fillet, step-height units                  .16     [0, .5]   0 = sharp foot
//   backSlope    tread fall from bund to foot, step units        .08     [0, .2]
//   bund         bund height above the tread edge, step units    .1      [0, .3]
//   bundWidth    bund half-width, fraction of step phase, > 0    .035    [.01, .1] (also where the tread starts)
//   water        paddy water line above tread edge, step units   .055    [< bund]
//   breakup      contour perturbation, steps                     .45     [0, 1]    terraces stop being iso-lines of x
//   breakupScale breakup noise frequency, per unit of p, > 0     .9
//   gully        gully half-width in noise units, 0 = none       .035    [0, .1]
//   gullyScale   gully noise frequency, per unit of p, > 0       .55
//   gullyCut     riser retreat inside a gully, steps             .35     [0, .5]
//   rows         crop rows per step along the contour, 0 = none  18
//   rowDepth     row relief, step units                          .025
//
// Result (Terrace)
//   h      terraced height, input units (paddy water NOT included)
//   water  paddy water-surface height, input units; below h wherever the paddy
//          cannot hold water, so `max(h, water)` is the flooded, continuous surface
//   level  integer level index (as float);  id  hash of level, 0..1
//   f      position within the step, 0 at the bund side → 1 at the next crest
//   span   this step's phase width hi − lo (in steps; v3)
//   tread, riser, bund, foot   0..1 masks (foot = talus apron where seepage wets)
//   rows   0..1 row-ridge phase on the tread (1 = ridge top), 0 off the tread
//   gully  0..1 gully/spillway mask
//
// Cost: 3 vnoise (breakup, gully) + ≤ 3 hash11 (level search). No loops.
//
// v3 changes. v2 left the march bound to the scene (`STEP_SCALE ≈ .15`), which
// was not conservative at riser crests where the hill is steep (overshoot on
// 4 k pixels, lip > 1 on 11 %) and needlessly slow on the flat paddies. v3 adds
// `terraceDistance()`: a two-zone Lipschitz bound. The tread interior has slope
// ≤ Lf (back-slope, rows), the faces and bunds ≤ Ls; a ball smaller than the
// distance to the nearest face/bund zone only sees Lf, so
//     d = max(min(dZone, (y − H)/√(1 + Lf²)), (y − H)/√(1 + Ls²))
// is conservative everywhere and only slows the march next to the walls. The
// caller gives an upper bound of |∇x| near p (`gradX`). Rows are meant as a
// contour mask at plausible plant spacing; keep rowDepth tiny (≤ .01) or 0.
// Supported extremes: jitter [0, .45], batter [.05, .6], crest [0, .4], talus
// [0, .5], backSlope [0, .2], bund [0, .3], bundWidth [.01, .1], water < bund,
// breakup [0, 1], gully [0, .1], gullyCut [0, .5], rows [0, 40], rowDepth [0, .03].
// Marching: STEP_SCALE ≈ .9 with terraceDistance(); the bound already holds.
// =============================================================================

struct TerraceSpec {
    float steps, jitter, batter, crest, talus, backSlope;
    float bund, bundWidth, water;
    float breakup, breakupScale, gully, gullyScale, gullyCut;
    float rows, rowDepth;
};

TerraceSpec terraceSpec() {
    return TerraceSpec(8., .4, .22, .12, .16, .08,
                       .1, .035, .055,
                       .45, .9, .035, .55, .35,
                       18., .025);
}

struct Terrace {
    float h, water, level, id, f, span;
    float tread, riser, bund, foot, rows, gully;
};

// Phase of the lower riser of level i. Shifts stay within ±jitter/2, so with
// jitter ≤ .45 consecutive edges stay ≥ .55 apart and the level search below
// needs at most one correction.
float terrace_edge(float i, float jitter) { return i + jitter * (hash11(i * .618 + 11.3) - .5); }

// Unit step profile P(f): tread line, battered face line, smax foot fillet,
// smin crest. P(0) = 0 and P(1) = 1 exactly because the face line reaches
// 1 + crest at f = 1 (outside the smin blend) and is far below the tread at f = 0.
// smin/smax with a zero blend radius are plain min/max (sharp crest or foot).
float terrace_profile(float f, TerraceSpec s) {
    float face = 1. + (f - 1.) / s.batter + s.crest;
    float foot = s.talus > 0. ? smax(-s.backSlope * f, face, s.talus) : max(-s.backSlope * f, face);
    return s.crest > 0. ? smin(foot, 1., s.crest) : min(foot, 1.);
}

Terrace terrace(float x, vec2 p, TerraceSpec s) {
    Terrace r;

    // Gully: a meandering iso-band of low-frequency noise. Inside it the riser
    // retreats uphill (phase pulled back) — a notch in plan — and the bund is breached.
    r.gully = s.gully > 0. ? fallstep(0., s.gully, abs(vnoise(p * s.gullyScale + 7.3) - .5)) : 0.;
    float t = x * s.steps - s.gullyCut * r.gully;
    if (s.breakup != 0.)
        t += s.breakup * (vnoise(p * s.breakupScale) + .5 * vnoise(p * s.breakupScale * 2.3 + 3.1) - .75);

    float i = floor(t), lo = terrace_edge(i, s.jitter), hi;
    if (t < lo) { hi = lo; i -= 1.; lo = terrace_edge(i, s.jitter); }
    else { hi = terrace_edge(i + 1., s.jitter); if (t >= hi) { i += 1.; lo = hi; hi = terrace_edge(i + 1., s.jitter); } }
    float f = (t - lo) / (hi - lo);

    float P = terrace_profile(f, s);

    // Bund: compact (1-u²)² bump on the outer edge, zero with zero slope at f = 0
    // so it sits on the crest of the riser below without a seam.
    float u = (f - s.bundWidth) / s.bundWidth;
    float bump = abs(u) < 1. ? (1. - u * u) * (1. - u * u) : 0.;
    float bund = s.bund * bump * (1. - r.gully);

    // Tread zone: inside the bund, before the foot fillet starts.
    float faceFoot = 1. - (1. + s.crest + s.backSlope) * s.batter;   // where the face line meets the tread
    r.tread = linstep(2. * s.bundWidth, 3. * s.bundWidth, f) * fallstep(faceFoot - .6 * s.batter, faceFoot, f);

    // Crop rows follow the contour because they are iso-lines of the phase f.
    float ridge = .5 + .5 * cos(TAU * f * s.rows);
    r.rows = ridge * r.tread * step(.5, s.rows);
    float rows = s.rowDepth * (r.rows - .5 * r.tread);

    float stepH = hi - lo;
    r.h = (lo + P * stepH + bund + rows) / s.steps;

    // Water is held only inside the bund crest (f > bundWidth); elsewhere the
    // returned line sits a full step below, so max(h, water) has no seam: at the
    // crest the bund top is above the line. Breached paddies drain.
    float line = lo + mix(s.water, -.05, r.gully);
    r.water = (f > s.bundWidth ? line : lo - 1.) / s.steps;

    r.level = i;
    r.id = hash11(i * 3.17 + 1.9);
    r.f = f;
    r.span = stepH;
    r.riser = smoothstep(.03, .2, P) * fallstep(.94, 1., P);
    r.bund = s.bund > 0. ? bump * (1. - r.gully) : 0.;
    r.foot = s.talus > 0. ? fallstep(0., 2. * s.talus, abs(1. + (f - 1.) / s.batter + s.crest + s.backSlope * f)) : 0.;
    return r;
}

// Conservative signed distance to the terraced surface y = surf, where `surf` is
// r.h, max(r.h, r.water) or any surface whose slope does not exceed the terraced
// one's (e.g. flat water). gradX: upper bound of |∇x| (input height) around p.
float terraceDistance(float y, float surf, Terrace r, float gradX, TerraceSpec s) {
    float j1 = 1. - clamp(s.jitter, 0., .45);                       // smallest step in phase units
    float bw = max(s.bundWidth, 1e-3), bat = max(s.batter, 1e-3);
    // |∇t|: input slope plus the breakup and gully noise gradients (vnoise ≤ 1.5·√2 per unit).
    float gt = s.steps * gradX + abs(s.breakup) * s.breakupScale * 2.12 * 2.15;
    if (s.gully > 0.) gt += s.gullyCut * s.gullyScale * 2.12 * 1.5 / s.gully;
    float G = gt / max(s.steps, 1e-3);                                // |∇h| = |dH/dt|·G
    // dH/dt bounds: tread (back-slope, rows, tread-mask edge) and walls (face, bund).
    float rowsL = s.rows >= .5 ? s.rowDepth * (PI * s.rows + 2. / bw) / j1 : 0.;
    // The gully also lowers the bund directly in p (bund·(1 − gully)), in world height units.
    float gb = s.gully > 0. ? s.bund * 1.5 * 2.12 * s.gullyScale / (s.gully * max(s.steps, 1e-3)) : 0.;
    float Lf = (s.backSlope + rowsL) * G + gb;
    float Ls = (max(1. / bat + s.backSlope, s.bund * 1.54 / (bw * j1)) + rowsL) * G + gb;
    // Phase distance from p to the wall zone [fs, 1] ∪ [0, 2·bundWidth].
    float fs = 1. - bat * (1. + s.crest + s.backSlope + s.talus);
    float dt = max(min(r.f - 2. * bw, fs - r.f), 0.) * r.span;
    float dZone = dt / max(gt, 1e-4);
    float e = y - surf, kf = sqrt(1. + Lf * Lf), ks = sqrt(1. + Ls * Ls);
    float bound = max(min(dZone, e / kf), e / ks);
    // Near the surface return e / k with k a smooth function of dZone alone, so the
    // gradient there is ∇e / k and the zone boundary never bends the normal; the
    // min keeps it under the bound everywhere.
    float k = mix(ks, kf, smoothstep(0., .1, dZone));
    return min(e / k, bound);
}

// First light over the terraces. Scene units are roughly ten metres.
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float phase;
vec3 sun;
float sq(float a){return a*a;}
// Two pitched tile roofs, continuous stone footings, sunlit eaves and timber posts.
const vec3 homestead=vec3(-2.035,.548,1.886);
vec3 barnSpace(vec3 p,bool small){
    vec3 q=p-homestead;
    if(small)q-=vec3(.53,-.02,-.143);
    q.xz=rot2(small?-.43:.18)*q.xz;
    return q/(small?.62:1.);
}
vec2 joinPart(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 house(vec3 q,float id){
    float roof=sdBox(vec3(q.x,.88*(q.y+.54*abs(q.z)-.28),q.z),vec3(.268,.014,.208));
    roof=min(roof,sdBox(q-vec3(0,.293,0),vec3(.275,.012,.015)));
    float wall=max(sdBox(q-vec3(0,.116,0),vec3(.22,.163,.135)),.88*(q.y+.54*abs(q.z)-.272));
    float plinth=sdBox(q-vec3(0,-.033,.022),vec3(.245,.078,.165));
    float step1=sdBox(q-vec3(.058,-.008,.206),vec3(.052,.039,.022));
    float step2=sdBox(q-vec3(.058,-.014,.239),vec3(.056,.029,.014));
    plinth=min(plinth,min(step1,step2));
    vec2 porch=vec2(abs(mod(q.x+.058,.116)-.058),q.z-.174);
    float strut=max(max(abs(q.x)-.237,abs(q.y-.108)-.077),max(porch.x,abs(porch.y))-.006);
    return joinPart(vec2(roof,id),vec2(min(min(wall,plinth),strut),id+1.));
}
vec2 oak(vec3 q,float scale,float seed){
    q/=scale;
    q.xz=rot2(seed*.71)*q.xz;
    q.x-=.16*cos(seed)*q.y;
    q.y*=.98+.13*sin(seed*1.7);
    vec3 c=q-vec3(.04,.405,0.);
    float crown=length(c*vec3(1.,1.16,1.))-.193;
    crown=min(crown,length(c-vec3(-.133,-.026,.073))-.147);
    crown=min(crown,length(c-vec3(.109,-.075,.098))-.122);
    crown=min(crown,length(c-vec3(-.054,.099,-.029))-.136);
    crown=min(crown,length(c-vec3(.064,-.018,-.148))-.116);
    if(crown<.12){
        vec3 g=q*13.7+seed;
        crown+=.11*(vnoise(g)-.49)+.066*(vnoise(g*2.89)-.52)+.043*(vnoise(g*6.1)-.5)+.023*(vnoise(g*13.)-.51);
    }
    float trunk=sdCylinder(q-vec3(.054*q.y,.117,0.),.017,.215);
    float limb=sdCylinder(vec3(q.x+.57*(q.y-.12),q.y-.227,q.z-.247*(q.y-.12)),.009,.118);
    return joinPart(vec2(scale*min(trunk,limb),5.),vec2(scale*crown*.46,6.));
}
vec2 farm(vec3 p){
    vec3 q=p-homestead;
    float bound=length(q-vec3(.026,.22,0.))-1.29;
    vec3 other=p-vec3(1.52,-.071,3.54);
    float small=length(other-vec3(0,.18,0))-.555;
    if(min(bound,small)>.17)return vec2(min(bound,small),0.);
    if(small<bound)return joinPart(oak(other,.84,4.2),oak(other-vec3(.29,-.045,-.07),.54,12.6));
    vec2 h=joinPart(house(barnSpace(p,false),1.),house(barnSpace(p,true),3.)*vec2(.62,1.));
    h=joinPart(h,oak(q-vec3(-.453,-.028,.003),1.19,3.1));
    h=joinPart(h,oak(q-vec3(-.778,-.016,.165),.69,8.6));
    h=joinPart(h,oak(q-vec3(.236,-.027,-.32),.87,19.6));
    h=joinPart(h,oak(q-vec3(.749,-.039,.146),.52,6.22));
    return h;
}

float plot(vec2 q){
    vec2 p=rot2(.18)*(q-homestead.xz);
    float edge=length(max(abs(p-vec2(.152,.004))-vec2(.503,.19),0.))-.059;
    edge=min(edge,length(p-vec2(-.623,.03))-.303);
    edge=min(edge,length(p-vec2(.38,-.201))-.205);
    return fallstep(.012,.136,edge+.053*(vnoise(q*13.)-.5)+.024*(vnoise(q*34.)-.5));
}
float track(vec2 q){
    vec2 v=q-homestead.xz;
    return fallstep(.018,.042,abs(v.y-.255+.209*v.x-.07*sin(5.*v.x)-.016*vnoise(14.*q)))
            *smoothstep(-.2,.03,v.x)*fallstep(.72,1.13,v.x);
}
float hill(vec2 p){
    vec2 q=p+.84*vec2(vnoise(.53*p+13.),vnoise(.43*p+31.));
    float valley=q.x-.96*sin(q.y*.67)-.38*q.y;
    float fold=1.18*cos(q.x*.75+.38*q.y)+.52*sin(q.y*.91-q.x*.38);
    // Fan deposited below the north shoulder, cut on its eastern side.
    vec2 a=p-vec2(1.5,1.7);
    float fan=1.48*exp(-sq(a.x+.53*a.y)-sq(.57*a.y));
    float cut=.93*exp(-sq((p.x-1.9+.34*p.y)*1.8)-sq((p.y-2.)*.55));
    float hollow=1.32*exp(-sq((p.x+.37*p.y-.74)*1.29)-sq((p.y-3.76)*1.33));
    return fan-cut-hollow+1.12*(vnoise(rot2(.63)*p*.86+7.3)-.5)+1.55*(.73*q.y+.86*sqrt(.28+valley*valley)+fold+2.25*(vnoise(.31*q+5.)-.5)+.32*(vnoise(q*.89)-.5)-2.35);
}
// A shallow feeder passing through spill notches in the outer banks.
float sluice(vec2 q){
    float d=q.y-3.19-.24*sin(2.28*q.x+.49)-.15*q.x-.051*vnoise(9.*q);
    return fallstep(.006,.021+.013*vnoise(q*18.),abs(d))*smoothstep(-1.96,-1.78,q.x)*fallstep(-.37,-.22,q.x);
}
Terrace field(vec2 q){
    TerraceSpec s=terraceSpec();
    s.steps=13.;s.batter=.166+.135*vnoise(q*1.65);s.jitter=.45;s.bundWidth=.025+.041*vnoise(q*3.6);
    s.bund=.112+.105*vnoise(q*7.1);s.backSlope=.063;s.water=.062;s.gully=0.;
    s.rows=15.;s.rowDepth=.003;s.breakup=.245;s.breakupScale=2.3;
    Terrace r=terrace(hill(q)/s.steps,q,s);
    // Neighbouring benches were partitioned independently.
    float bearing=hash11(r.level*1.89+9.);
    vec2 axis=rot2((bearing-.5)*1.72)*vec2(.53,.74);
    float div=dot(q,axis)*(.63+.62*r.id)+.92*r.id+.23*vnoise(q*1.18+19.*bearing)
              +.012*vnoise(q*11.)+.083*sin(q.x*2.7-q.y*1.5);
    float crop=hash12(vec2(floor(div)+3.,r.level-7.));
    float bank=fallstep(.006,.027+.034*vnoise(q*2.3+15.),abs(fract(div+.5)-.5)) *smoothstep(.005,.068,r.f)*fallstep(.74,.82,r.f);
    r.h+=bank*(.018+.02*vnoise(q*8.));
    r.bund=max(r.bund,bank);
    if(crop<.049)crop=.17+crop;
    float drain=sluice(q);
    r.h-=drain*(.006+.014*r.bund);
    r.bund*=1.-drain;
    r.tread*=1.-drain;
    r.id=crop;
    if(crop>.55 || crop<.1)r.water=r.h-1.;
    return r;
}
float wild(vec2 q){
    float spur=exp(-sq((q.x-2.41+.53*q.y)*1.46)-sq((q.y-2.24)*.72));
    float n=.563*spur+vnoise(q*.36+vec2(43.1,17.))+.34*vnoise(q*1.2)+.16*vnoise(q*3.4);
    return smoothstep(1.047,1.407,n+.085*max(0.,abs(q.x)-3.)+.086*max(0.,-q.y-5.));
}
float canopy(vec2 q,float w){
    if(w<.001)return 0.;
    vec2 g=rot2(.51)*q*2.39+.47*vec2(vnoise(q*1.9),vnoise(q*2.2+19.));
    float age=vnoise(q*.87+11.);
    float mass=0.;
    for(int j=0;j<2;j++){
        vec2 u=g+float(j)*vec2(.47,.54);
        vec3 seed=hash32(floor(u));
        vec2 a=fract(u)-.5-.24*(seed.xy-.5);
        float rad=.22+.156*seed.x;
        mass=max(mass,(.063+.157*seed.z)*sqrt(max(0.,1.-dot(a,a)/(rad*rad))));
    }
    float brush=.114*vnoise(q*7.)+.085*vnoise(q*18.)+.057*vnoise(q*38.)+.046*vnoise(q*81.);
    return sqrt(w)*(.019+brush+mass*(.43+.72*age));
}
// Transplant clusters live in rows with gaps where establishment failed.
float shoots(vec2 q, Terrace r){
    if(r.id<.285 || r.id>.55 || r.water<=r.h)return 0.;
    vec2 g=rot2(1.7*r.id)*q*(31.+13.*r.id)+vec2(1.38*vnoise(q*2.4),1.17*vnoise(q*1.6+7.));
    vec2 a=fract(g)-.5+.41*(hash22(floor(g))-.5);
    return fallstep(.029,.282,length(a*vec2(1.26,.96)))*smoothstep(.29,.52,r.id)
        *r.tread*smoothstep(.26,.69,vnoise(q*5.)+.3*hash12(floor(g)));
}
float pointBank(vec2 q){
    vec2 a=rot2(.31)*(q-vec2(1.62,3.5));
    return fallstep(.16,.36,length(a*vec2(.79,1.21))+.068*(vnoise(q*9.)-.5));
}
float land(vec2 q){
    Terrace r=field(q);
    float w=wild(q);
    float hh=max(r.water+.019*shoots(q,r),r.h)+canopy(q,w);
    // Dry building pad and a narrow path to the slope behind it.
    vec2 pad=rot2(.18)*(q-homestead.xz);
    float slope=.554-.025*smoothstep(.234,.482,pad.x);
    float yard=plot(q);
    float hummock=vnoise(q*63.)-.5;
    float berm=yard;
    hh=mix(hh,slope+.006*hummock,berm);
    hh+=.003*track(q)*yard;
    float grassZone=(1.-smoothstep(.16,.96,berm))*max(r.bund,r.riser);
    if(r.h>=r.water)hh+=grassZone*(.014*(vnoise(q*31.)-.44)+.009*hummock)+r.tread*(.005+.005*hummock);

    if(r.id>.55 && r.tread>.0 && w<.14){
        float stand=smoothstep(.56,.72,r.id)*(.56+.44*smoothstep(.18,.57,vnoise(q*4.6)+.32*vnoise(q*19.)));
        float bend=sin(dot(q,vec2(3.,6.))+4.*vnoise(q*5.)-phase*2.);
        float tufts=vnoise(q*vec2(79.,51.)+.44*r.rows+vec2(.084*bend,0.));
        hh+=fallstep(.0,.14,w)*stand*(.032+.013*tufts+.005*r.rows+.011*vnoise(q*17.))*r.tread*(1.-berm)*(1.-r.bund);
    }
    hh=mix(hh,-.074+.014*hummock,pointBank(q));
    return hh;
}
vec3 sky(vec3 ray){
    float sunward=pow(sat(dot(ray,sun)),9.);
    vec3 c=mix(vec3(.97,.64,.39),vec3(.20,.38,.56),smoothstep(-.03,.65,ray.y));
    float cl=fbm(vec2(.05*sin(phase),.024*cos(phase))+ray.xz/(.24+max(ray.y,0.))*vec2(1.5,4.));
    return mix(c,vec3(1.18,.99,.75),smoothstep(.47,.73,cl)*.63)+sunward*vec3(.91,.53,.23);
}
vec3 ridges(vec3 rd){
    float x=rd.x/max(.1,-rd.z),y=rd.y/max(.1,-rd.z);
    vec3 bg=sky(rd);
    for(int i=0;i<5;i++){
        float k=float(i),f=x*(3.+.7*k)+7.5*k;
        float h=.053-.066*k+.17*(fbm(vec2(f,5.+k))-.52)+.075*sin(f*.81+k)+.031*(vnoise(vec2(f*3.7,k+22.))-.5)+.028*(fbm(vec2(f*15.,k))-.5)+.005*(vnoise(vec2(f*143.,k))-.5);
        float shade=.47*fbm(vec2(f*2.+y*16.,y*9.))+.33*fbm(vec2(f*8.,y*60.))+.2*fbm(vec2(f*43.,y*230.));
        vec3 tree=vec3(.033,.074,.066)*(.01+2.44*shade);
        float mist=clamp(.89-.19*k+1.1*(h-y)+.35*(fbm(vec2(f*.8+.081*sin(phase+.4*k),y*23.+.033*cos(phase)))-.44),0.,1.);
        vec3 fog=mix(vec3(.373,.506,.535),vec3(1.,.69,.42),pow(sat(dot(rd,sun)),9.));
        bg=mix(bg,mix(tree,fog*.9,mist),fallstep(h-.002,h+.001,y));
    }
    float glow=pow(sat(dot(rd,normalize(vec3(.42,.063,-1.)))),18.);
    float beam=fbm(vec2(x*4.-3.*y,y*1.3));
    return bg+glow*vec3(1.,.51,.19)*(.49+.22*beam);
}
float shadow(vec3 p){
    float sh=1.,t=.015;
    for(int i=0;i<28;i++){
        vec3 a=p+sun*t;
        float h=min(a.y-land(a.xz),farm(a).x);
        sh=min(sh,12.*h/t);
        if(sh<.01||t>4.)break;
        t+=clamp(.43*h,.013,.35);
    }
    return sat(sh);
}
vec3 sampleScene(vec2 uv){
    float yaw=.205,el=.436;
    float dist=9.1;
    vec3 aim=vec3(0.,.08,0.);
    if(uCamMode==1){dist=3.75;el=.55;aim=homestead+vec3(.23,.12,.17);dist=2.48;}
    vec3 fw=vec3(sin(yaw)*cos(el),-sin(el),-cos(yaw)*cos(el));
    vec3 rt=vec3(cos(yaw),0.,sin(yaw));
    vec3 ro=aim-dist*fw,rd=normalize(fw+uv.x*rt+uv.y*cross(rt,fw));
    float t=.4,lastT=t;
    vec3 p;bool hit=false;
    for(int i=0;i<240;i++){
        p=ro+rd*t;
        if(t>19.)break;
        float h=min(p.y-land(p.xz),farm(p).x*1.8);
        if(h<.00065){
            if(h<0.){
                for(int j=0;j<6;j++){
                    float mid=.5*(lastT+t);
                    vec3 pt=ro+rd*mid;
                    if(pt.y>land(pt.xz)&&farm(pt).x>0.)lastT=mid;else t=mid;
                }
                p=ro+rd*t;
            }
            hit=true;break;
        }
        lastT=t;
        t+=max(.001,.285*h);
    }
    vec3 bg=ridges(rd);
    if(!hit)return bg;
    vec2 q=p.xz;
    Terrace r=field(q);
    float w=wild(q);
    float e=clamp(.43*t/uResolution.y,.0015,.011);
    vec2 d=vec2(e,0);
    vec3 n=normalize(vec3(land(q-d)-land(q+d),2.*e,land(q-d.yx)-land(q+d.yx)));
    vec2 houseHit=farm(p);
    if(houseHit.x<.00041){
        vec2 u=vec2(.0012,0.);
        n=normalize(vec3(farm(p+u.xyy).x-farm(p-u.xyy).x,farm(p+u.yxy).x-farm(p-u.yxy).x,farm(p+u.yyx).x-farm(p-u.yyx).x));
    }
    float sh=shadow(p+vec3(0,.004,0)+n*.005);
    float f=fbm(q*5.),fine=vnoise(q*103.),b=vnoise(q*26.);
    float occ=1.-.53*r.foot;
    float m=smoothstep(.03,.68,abs(r.f-.37));
    float air=smoothstep(4.,19.,t);
    float cloud=fbm(q*.31+2.+vec2(.067*cos(phase),.036*sin(phase)));
    float sunlit=sh*(.23+.77*smoothstep(.286,.565,cloud));
    float ribbon=fbm(vec2(.63*q.x+.25*q.y,.12*q.y));
    sunlit*=.48+.58*smoothstep(.22,.51,ribbon);
    vec3 gold=vec3(1.87,1.22,.53)*sunlit;
    vec3 amb=vec3(.166,.241,.32)*(.52+.48*n.y);
    vec3 col;
    vec2 yardLocal=rot2(.18)*(q-homestead.xz);
    float yard=plot(q);
    if(houseHit.x<.00041){
        vec3 alb;
        float id=houseHit.y;
        if(id>4.5){
            float g=fbm(p*34.)+.36*(vnoise(p*131.)-.5);
            alb=mix(vec3(.011,.053,.021),vec3(.215,.318,.054),smoothstep(.26,.88,g));
            if(id<5.5)alb=vec3(.095,.052,.018)*(.58+g);
            col=alb*(amb*(.84+.4*n.y)+gold*(.43+.73*sat(dot(n,sun))));
        }else{
            vec3 local=barnSpace(p,id>2.5);
            if(id==1.||id==3.){
                float seam=sin(local.x*345.);
                float course=fract(abs(local.z)*64.);
                float patina=fbm(local.xz*21.+id);
                float tile=.61+.16*seam+.15*fract(abs(local.z)*68.)+.31*hash12(floor(local.xz*vec2(55.,68.)));
                alb=(id==1.?vec3(.40,.101,.033):vec3(.133,.102,.073))*tile;
                alb*= (.67+.56*patina)*(.71+.29*smoothstep(.0,.22,course))*(.94+.11*seam);
                if(abs(local.z)<.014)alb=vec3(.45,.153,.059);
            }else{
                alb=vec3(.71,.52,.31);
                if(abs(local.x-.058)<.036 && local.z>.12 && local.y<.166)alb=vec3(.08,.029,.013);
                else if(local.y<.046)alb=vec3(.111,.092,.065)*(.56+fine);
                else if(abs(local.x)>.208||local.z>.148||local.y>.165)alb=vec3(.104,.041,.018);
                else if(local.z>.12&&abs(fract((local.x+.067)*7.5)-.5)<.251&&abs(local.y-.1)<.043)alb=vec3(.018,.012,.009);
            }
            alb*=.81+.25*fine+.22*b;
            if(abs(local.z)<.14&&local.y>.046&&local.y<.155&&mod(local.x+.033,.071)<.005)alb*=.35;
            if(local.y<.046)alb*=.7+.53*hash12(floor(vec2(local.x*28.+.5*floor(local.y*55.),local.y*55.)));
            if(id==2.||id==4.)alb*=.56+.44*fallstep(.08,.19,local.y);
            col=alb*(amb*1.39+gold*(.18+.86*sat(dot(n,sun)))+vec3(.094,.041,.01));
        }
    }else if(r.water>r.h&&canopy(q,w)<.011&&yard<.02&&pointBank(q)<.015){
        vec2 wind=vec2(cos(phase),sin(phase));
        float wave=.17*sin(q.x*24.+q.y*89.+f*14.-phase*2.)+.12*sin(q.y*143.-q.x*38.+b*4.-phase*3.);
        wave+=.84*(vnoise(q*vec2(22.,72.)+.74*wind)-.5);
        wave*=.37+.63*smoothstep(.23,.74,vnoise(q*2.+wind*.32));
        vec3 ref=reflect(rd,normalize(vec3(.022*(b-.5),1.,.055*wave)));
        float glare=pow(sat(dot(ref,sun)),110.);
        float skyOpen=1.;
        for(int i=1;i<=12;i++){
            float a=.009*float(i)+.011*float(i*i);
            vec3 v=p+a*ref;
            float clear=min(v.y-land(v.xz),farm(v).x);
            skyOpen=min(skyOpen,smoothstep(-.06,.068,clear/a));
        }
        float fres=.045+.77*pow(1.-abs(rd.y),4.);
        vec3 water=mix(vec3(.047,.068,.043),vec3(.023,.056,.069),r.id*1.75);
        vec3 env=mix(vec3(.014,.047,.037),mix(vec3(.165,.234,.296),sky(ref),smoothstep(.83,.995,dot(ref,sun))*.67),skyOpen);
        float shore=smoothstep(.0,.008,r.water-r.h);
        col=water*(.29+.45*sunlit)*(.7+.45*f)+env*(fres+.134)*(.36+.64*shore);
        col+=vec3(1.94,.89,.27)*glare*sunlit*skyOpen*(.6+wave*.7);
        float edge=smoothstep(.052,.165,r.f)*fallstep(.51,.765,r.f);
        float glimmer=pow(sat(dot(ref,sun)),50.);
        col+=vec3(1.,.66,.29)*glimmer*skyOpen*(.06+.24*abs(wave));
        float rip=.5+.43*wave;
        col*=.74+.31*edge+.25*(rip-.5);
        // Reflected dikes, shallow ochre soil and sparse emergent rows.
        float seedlings=shoots(q,r)*fallstep(.003,.009,e);
        col=mix(col,vec3(.067,.127,.03)*(.29+.68*sunlit),.83*smoothstep(.08,.59,seedlings));
        col*=.62+.38*occ;
    }else{
        float row=.5+(r.rows-.5)*fallstep(.005,.024,e);
        float plant=r.tread*fallstep(.12,.42,r.bund)*(1.-pointBank(q))*smoothstep(.57,.64,r.id);
        float green=smoothstep(.694,.989,r.id+.22*(f-.5));
        float gust=sin(6.*q.y+3.*q.x+f*4.-phase*2.)*smoothstep(.18,.61,f);
        float panicles=vnoise(rot2(.37)*q*vec2(141.,92.)+vec2(.24*gust,0.));
        vec3 crop=mix(vec3(.124,.206,.036),vec3(.404,.263,.059),green);
        float blades=vnoise(q*vec2(163.,142.)+.088*vec2(gust,0.)*plant*(1.-yard));
        float light=.24+.46*f+.28*b+.38*fine+.18*row+.47*blades;
        vec3 walls=mix(vec3(.095,.061,.032),vec3(.062,.107,.024),smoothstep(.31,.67,f+.22*(b-.5)));
        vec3 soil=mix(walls,vec3(.184,.122,.051),r.bund*.8);
        vec3 base=mix(soil,crop,plant)*light;
        float path=max(track(q),fallstep(.026,.059,abs(yardLocal.y-.255+.08*yardLocal.x+.02*b))*yard);
        vec3 lawn=mix(vec3(.094,.138,.023),vec3(.236,.161,.076),smoothstep(.3,.73,f+.23*(b-.5)));
        base=mix(base,lawn*light,yard);
        base=mix(base,vec3(.36,.222,.115)*light,path*yard);
        float cover=smoothstep(.38,.61,b+.3*(f-.5));
        base=mix(base,vec3(.092,.133,.024)*light,(1.-plant)*cover*.68);
        occ*=.45+.55*smoothstep(.0,.093,houseHit.x);
        if(w>.003){
            float leaf=.104+fbm(p*28.)+.55*(vnoise(p*113.)-.5);
            base=mix(base,mix(vec3(.018,.056,.028),vec3(.17,.25,.045),smoothstep(.32,.73,leaf)),smoothstep(0.,.18,w));
            occ*=.83+.63*smoothstep(.076,.29,canopy(q,w));
        }
        float heads=plant*(1.-yard)*fallstep(.0,.13,w);
        float tilt=mix(sat(dot(n,sun)),.23+.39*panicles+.18*blades+.11*gust,.79*heads);
        base*=1.+heads*(.62*(panicles-.5)+.31*(blades-.5));
        base=mix(base,vec3(.139,.077,.041)*light,.68*r.tread*fallstep(.555,.625,r.id)*(1.-yard));
        col=base*(amb*occ+gold*(.095+.905*tilt))*occ;
        col+=vec3(.095,.058,.009)*smoothstep(.47,.73,b)*sunlit*plant*blades;
    }
    float flow=smoothstep(.29,.97,sluice(q))*(1.-yard)*step(r.water,r.h);
    col=mix(col,vec3(.045,.068,.07)*(.32+.51*sunlit+.39*fine)+vec3(.124,.117,.09)*r.riser*(.5+.5*sin(81.*q.x-4.*phase+3.*b)),flow);
    float mist=air*(.455+.46*fbm(vec2(q.x*.31,q.y*.97)));
    mist+=.097*exp(-sq((p.y-.045)*1.6))*smoothstep(6.,12.,t)*smoothstep(.3,.68,fbm(q*.88+vec2(.075*sin(phase),.024*cos(phase))));
    vec3 haze=mix(vec3(.38,.47,.54),vec3(.98,.62,.36),pow(sat(dot(rd,sun)),8.));
    col=mix(col,haze,sat(mist*mist));
    float aerial=pow(sat(dot(rd,normalize(vec3(.44,.012,-1.)))),20.);
    float shaft=fbm(vec2((rd.x-.9*rd.y)*12.,.33*rd.y));
    col+=aerial*vec3(.18,.087,.023)*smoothstep(6.,14.,t)*(.3+shaft);
    return mix(col,bg,smoothstep(14.,19.,t));
}
void main(){
    phase=TAU*fract(uTime/3.);
    sun=normalize(vec3(.488,.362,-.94));
    if(uLightMode==2)sun=normalize(vec3(-.89,.26,-.26));
    if(uLightMode==3)sun=normalize(vec3(-.12,.47,-.91));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*.90;
    vec3 c=.5*(sampleScene(uv+vec2(.2,.22)/uResolution.y)+sampleScene(uv-vec2(.2,.22)/uResolution.y));
    c*=1.02-.53*dot(uv,uv);
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
    c=mix(vec3(dot(c,vec3(.2126,.7152,.0722))),c,.88);
    c+=vec3(.006,.016,.031)*(1.-c);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
